param(
    [Parameter(Mandatory = $true)] [string] $OutImage,
    [string] $Adb = 'E:\default-workspace\tools\platform-tools\adb.exe',
    [string] $PinfileBinary = 'E:\default-workspace\z80u-collect\repos\data-a-live\tools\pinfile\pinfile',
    [string] $RemoteImage = '/data/local/tmp/iosroot.img',
    [string] $Userdata = '/dev/block/sda12',
    [string] $RemoteStage = '/data/local/tmp/iosroot-readback.img',
    [long] $ExpectedSize = 17179869184,
    [string] $ExpectedSha256 = '',
    [ValidateSet('Stream', 'Pull')]
    [string] $ReadMode = 'Stream',
    [switch] $SkipDeviceHash
)

$ErrorActionPreference = 'Stop'
$remotePinfile = '/data/local/tmp/pinfile'

function Invoke-AdbText([string] $Command) {
    $value = & $Adb shell $Command
    if ($LASTEXITCODE -ne 0) { throw "adb shell failed: $Command" }
    return (($value -join "`n").Trim())
}

if (-not (Test-Path -LiteralPath $Adb -PathType Leaf)) { throw "adb not found: $Adb" }
if (-not (Test-Path -LiteralPath $PinfileBinary -PathType Leaf)) {
    throw "pinfile binary not found: $PinfileBinary"
}
if (Test-Path -LiteralPath $OutImage) { throw "refusing to overwrite $OutImage" }
if ($ExpectedSha256 -and $ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "ExpectedSha256 must be a 64-digit hexadecimal SHA-256"
}

$devices = & $Adb devices
$online = @($devices | Where-Object { $_ -match '^\S+\s+device$' })
if ($online.Count -ne 1) { throw "exactly one ADB device is required; found $($online.Count)" }
if ((Invoke-AdbText 'id -u') -ne '0') { throw 'adb shell is not root' }

Write-Host "Installing pinned-file helper: $PinfileBinary"
& $Adb push $PinfileBinary $remotePinfile | Out-Host
if ($LASTEXITCODE -ne 0) { throw "adb push failed for pinfile: $LASTEXITCODE" }
Invoke-AdbText "chmod 755 $remotePinfile" | Out-Null

$status = Invoke-AdbText "$remotePinfile status $RemoteImage"
if ($status -notmatch 'pinned \(GC move failures 0\)' -or
    $status -notmatch "size $ExpectedSize bytes") {
    throw "remote image is not the expected pinned image: $status"
}

New-Item -ItemType Directory -Path (Split-Path -Parent $OutImage) -Force | Out-Null
$workImage = $OutImage + '.part'
$stderr = $OutImage + '.adb.stderr.txt'
if (Test-Path -LiteralPath $workImage) { throw "refusing to overwrite $workImage" }
if ($ReadMode -eq 'Pull') {
    $stageStatus = Invoke-AdbText "if [ -e $RemoteStage ]; then echo present; else echo absent; fi"
    if ($stageStatus -ne 'absent') {
        throw "refusing to overwrite existing device staging file: $RemoteStage"
    }
}

$start = Get-Date
if ($ReadMode -eq 'Stream') {
    Write-Host "Streaming $ExpectedSize bytes with rawread to $workImage"
    $process = Start-Process -FilePath $Adb -ArgumentList @(
        'exec-out', $remotePinfile, 'rawread', $RemoteImage, $Userdata,
        $ExpectedSize.ToString()
    ) -NoNewWindow -PassThru -RedirectStandardOutput $workImage `
        -RedirectStandardError $stderr
    if (-not $process.WaitForExit(3600 * 1000)) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        throw 'adb rawread timed out'
    }
    if ($process.ExitCode -ne 0) {
        throw "adb rawread failed with exit code $($process.ExitCode); see $stderr"
    }
    $seconds = ((Get-Date) - $start).TotalSeconds
    Write-Host ("PASS  adb exec-out rawread {0:N1} MiB/s in {1:N1}s" -f
        ($ExpectedSize / 1MB / $seconds), $seconds)
} else {
    try {
        Write-Host "Staging $ExpectedSize bytes on the device through rawread"
        $deviceReadStart = Get-Date
        Invoke-AdbText "$remotePinfile rawread $RemoteImage $Userdata $ExpectedSize > $RemoteStage" |
            Out-Null
        $deviceReadSeconds = ((Get-Date) - $deviceReadStart).TotalSeconds
        $stageBytes = Invoke-AdbText "stat -c %s $RemoteStage"
        if ($stageBytes -ne $ExpectedSize.ToString()) {
            throw "device rawread staging size is $stageBytes, expected $ExpectedSize"
        }
        Write-Host ("PASS  device rawread {0:N1} MiB/s in {1:N1}s" -f
            ($ExpectedSize / 1MB / $deviceReadSeconds), $deviceReadSeconds)

        Write-Host "Pulling the staged readback to $workImage"
        $pullStart = Get-Date
        & $Adb pull $RemoteStage $workImage | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "adb pull failed with exit code $LASTEXITCODE"
        }
        $pullSeconds = ((Get-Date) - $pullStart).TotalSeconds
        Write-Host ("PASS  adb pull {0:N1} MiB/s in {1:N1}s" -f
            ($ExpectedSize / 1MB / $pullSeconds), $pullSeconds)
        $seconds = ((Get-Date) - $start).TotalSeconds
    } finally {
        try {
            Invoke-AdbText "rm -f $RemoteStage" | Out-Null
        } catch {
            Write-Warning "could not remove device staging file ${RemoteStage}: $_"
        }
    }
}
if ((Get-Item -LiteralPath $workImage).Length -ne $ExpectedSize) {
    throw "rawread produced $((Get-Item -LiteralPath $workImage).Length) bytes"
}
Write-Host ("PASS  end-to-end rawread {0:N1} MiB/s in {1:N1}s" -f
    ($ExpectedSize / 1MB / $seconds), $seconds)

$hostHash = (Get-FileHash -LiteralPath $workImage -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "host sha256: $hostHash"
if ($ExpectedSha256 -and $hostHash -ne $ExpectedSha256.ToLowerInvariant()) {
    throw "host hash mismatch: expected=$($ExpectedSha256.ToLowerInvariant()) actual=$hostHash"
}
if (-not $SkipDeviceHash) {
    $deviceHashLine = Invoke-AdbText "$remotePinfile rawhash $RemoteImage $Userdata $ExpectedSize"
    if ($deviceHashLine -notmatch "^([0-9a-f]{64})\b") {
        throw "cannot parse device rawhash: $deviceHashLine"
    }
    $deviceHash = $matches[1]
    if ($deviceHash -ne $hostHash) {
        throw "device/host raw hash mismatch: device=$deviceHash host=$hostHash"
    }
    Write-Host 'PASS  device and host raw hashes match'
} elseif (-not $ExpectedSha256) {
    Write-Host 'WARN  device hash skipped without a published host hash'
}

Move-Item -LiteralPath $workImage -Destination $OutImage
Remove-Item -LiteralPath $stderr -Force -ErrorAction SilentlyContinue
Write-Host "PASS  readback image: $OutImage"
