param(
    [Parameter(Mandatory = $true)] [string] $Image,
    [Parameter(Mandatory = $true)] [string] $ExtentsJson,
    [string] $Adb = 'E:\default-workspace\tools\platform-tools\adb.exe',
    [string] $PinfileBinary = 'E:\default-workspace\z80u-collect\repos\data-a-live\tools\pinfile\pinfile',
    [string] $RemoteImage = '/data/local/tmp/iosroot.img',
    [string] $StageImage = '/data/local/tmp/iosroot-source-20261122.img',
    [string] $Userdata = '/dev/block/sda12',
    [ValidateRange(1, 64)] [int] $ImportThreads = 8,
    [switch] $SkipStageHash,
    [switch] $KeepStage,
    [switch] $Write
)

$ErrorActionPreference = 'Stop'
$pinfile = '/data/local/tmp/pinfile'
$expectedSize = 17179869184

function Invoke-AdbText([string] $Command) {
    $value = & $Adb shell $Command
    if ($LASTEXITCODE -ne 0) { throw "adb shell failed: $Command" }
    return (($value -join "`n").Trim())
}

if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) { throw "image not found: $Image" }
if (-not (Test-Path -LiteralPath $ExtentsJson -PathType Leaf)) { throw "extent table not found: $ExtentsJson" }
if (-not (Test-Path -LiteralPath $Adb -PathType Leaf)) { throw "adb not found: $Adb" }
if (-not (Test-Path -LiteralPath $PinfileBinary -PathType Leaf)) {
    throw "pinfile binary not found: $PinfileBinary"
}
if ((Get-Item -LiteralPath $Image).Length -ne $expectedSize) { throw "image is not 16 GiB" }

$devices = & $Adb devices
$online = @($devices | Where-Object { $_ -match '^\S+\s+device$' })
if ($online.Count -ne 1) { throw "exactly one ADB device is required; found $($online.Count)" }
if ((Invoke-AdbText 'id -u') -ne '0') { throw 'adb shell is not root' }

Write-Host "Installing pinned-file helper: $PinfileBinary"
& $Adb push $PinfileBinary $pinfile | Out-Host
if ($LASTEXITCODE -ne 0) { throw "adb push failed for pinfile: $LASTEXITCODE" }
Invoke-AdbText "chmod 755 $pinfile" | Out-Null

$status = Invoke-AdbText "$pinfile status $RemoteImage"
if ($status -notmatch 'pinned \(GC move failures 0\)' -or
    $status -notmatch "size $expectedSize bytes") {
    throw "remote image is not the expected pinned 16 GiB file: $status"
}

$saved = Get-Content -Raw -Encoding utf8 -LiteralPath $ExtentsJson | ConvertFrom-Json
$currentText = Invoke-AdbText "$pinfile extents $RemoteImage --json"
$current = $currentText | ConvertFrom-Json
if ([int64]$saved.size -ne $expectedSize -or [int64]$current.size -ne $expectedSize) {
    throw 'extent JSON size is not 16 GiB'
}
if ($saved.file -ne $RemoteImage -or $current.file -ne $RemoteImage) {
    throw "extent JSON path does not name $RemoteImage"
}
$savedExt = $saved.extents | ConvertTo-Json -Compress -Depth 4
$currentExt = $current.extents | ConvertTo-Json -Compress -Depth 4
if ($savedExt -ne $currentExt) { throw 'F2FS extents changed; refusing to write' }
Write-Host "PASS  pinned 16 GiB file and $($saved.extents.Count) extents match"

$firstRead = Invoke-AdbText "$pinfile rawreadat $RemoteImage $Userdata 0 4096 | sha256sum"
$lastOffset = $expectedSize - 4096
$lastRead = Invoke-AdbText "$pinfile rawreadat $RemoteImage $Userdata $lastOffset 4096 | sha256sum"
Write-Host "raw first block baseline: $firstRead"
Write-Host "raw last block baseline:  $lastRead"
Write-Host 'PASS  first and last extent blocks are readable through raw userdata'

$imageHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Image).Hash.ToLowerInvariant()
Write-Host "image SHA-256: $imageHash"
if (-not $Write) {
    Write-Host 'Read-only preflight passed. Re-run with -Write to stream the image into the pinned extents.'
    exit 0
}

$stageStatus = Invoke-AdbText "if [ -e $StageImage ]; then echo present; else echo absent; fi"
if ($stageStatus -ne 'absent') {
    throw "refusing to overwrite existing device staging file: $StageImage"
}

Write-Host "Uploading image to temporary device input: $StageImage"
$pushStart = Get-Date
& $Adb push $Image $StageImage
if ($LASTEXITCODE -ne 0) { throw "adb push failed with exit code $LASTEXITCODE" }
$pushSeconds = ((Get-Date) - $pushStart).TotalSeconds
Write-Host ("PASS  adb push {0:N1} MiB/s" -f ($expectedSize / 1MB / $pushSeconds))
$stageBytes = Invoke-AdbText "stat -c %s $StageImage"
if ($stageBytes -ne $expectedSize.ToString()) {
    throw "uploaded staging size mismatch: expected=$expectedSize actual=$stageBytes"
}
if (-not $SkipStageHash) {
    $stageHash = Invoke-AdbText "sha256sum $StageImage"
    if ($stageHash -notmatch "(?m)^$imageHash\b") {
        throw "uploaded staging hash mismatch: image=$imageHash device=$stageHash"
    }
    Write-Host 'PASS  staged input hash matches the published image'
} else {
    Write-Host 'INFO  staged input hash skipped; the mandatory post-import raw hash is the integrity gate'
}

Write-Host "Importing $expectedSize bytes with $ImportThreads threads through pinfile -> $Userdata"
$importStart = Get-Date
$rawOutput = Invoke-AdbText "PINFILE_THREADS=$ImportThreads $pinfile rawimport $RemoteImage $Userdata $StageImage --yes"
if ($rawOutput) { Write-Host $rawOutput }
if ($rawOutput -notmatch "imported $expectedSize bytes with (\d+) threads") {
    throw "rawimport did not report the complete image: $rawOutput"
}
$actualThreads = [int]$matches[1]
$importSeconds = ((Get-Date) - $importStart).TotalSeconds
Write-Host ("PASS  pinfile rawimport {0:N1} MiB/s with {1} threads" -f
    ($expectedSize / 1MB / $importSeconds), $actualThreads)

$rawHash = Invoke-AdbText "$pinfile rawhash $RemoteImage $Userdata $expectedSize"
if ($rawHash -notmatch "(?m)^$imageHash\b") {
    throw "raw hash mismatch: image=$imageHash device=$rawHash"
}
$signature = Invoke-AdbText "$pinfile rawreadat $RemoteImage $Userdata 0 4096 | dd bs=1 skip=1024 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n'"
if ($signature -ne '4858') { throw "post-write HFSX signature missing: '$signature'" }
Write-Host 'PASS  raw 16 GiB hash and HFSX signature match the published image'
if (-not $KeepStage) {
    Invoke-AdbText "rm -f $StageImage" | Out-Null
}
$totalSeconds = ((Get-Date) - $pushStart).TotalSeconds
Write-Host ("PASS  end-to-end image import {0:N1} MiB/s in {1:N1}s" -f
    ($expectedSize / 1MB / $totalSeconds), $totalSeconds)
