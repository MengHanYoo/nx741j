#requires -Version 5.1
<#
  Restore a local 16 GiB HFSX image through its pinned userdata extents.

  This is a recovery tool for the proven Route A root. It writes only the
  physical ranges named by the extent table and verifies every extent from
  the device before resetting. It does not alter the GPT, F2FS metadata,
  efisp, boot_a, or any range outside userdata.
#>
param(
    [Parameter(Mandatory = $true)][string]$Image,
    [Parameter(Mandatory = $true)][string]$ExtentsJson,
    [string]$ExpectedSha256 = 'ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4',
    [long]$ExpectedSize = 17179869184,
    [long]$UserdataFirstLba = 4875048,
    [long]$UserdataLastLba = 248838138,
    [int]$Lun = 0,
    [string]$Label = 'userdata',
    [int]$TimeoutSec = 300,
    [switch]$PreflightOnly,
    [switch]$NoReboot,
    [switch]$SkipSahara,
    [switch]$SkipConfigure,
    [switch]$SkipRootContentGate,
    [switch]$KeepWork
)

$ErrorActionPreference = 'Stop'
$SectorSize = 4096
$Devprg = 'E:\default-workspace\_tmp\edlbf'
$ToolDir = 'E:\default-workspace\_tmp\edl-tools'
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Work = Join-Path $Repo ('out\proven-route\root-extent-write-' + $Stamp)
$ReportPath = Join-Path $Work 'report.json'

function Log([string]$Message) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message
    Write-Output $line
    Add-Content -LiteralPath (Join-Path $Work 'write.log') -Value $line -Encoding UTF8
}

function Fail([string]$Message) {
    Log ('FAILED: ' + $Message)
    throw $Message
}

function Get-EdlPort {
    $device = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -match 'Qualcomm HS-USB QDLoader 9008' } |
        Select-Object -First 1
    if ($device -and $device.FriendlyName -match 'COM(\d+)') {
        return 'COM' + $matches[1]
    }
    return $null
}

function ConvertTo-WslPath([string]$Path) {
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    if ($resolved -match '^([A-Za-z]):\\(.*)$') {
        return '/mnt/' + $matches[1].ToLowerInvariant() + '/' +
            $matches[2].Replace('\', '/')
    }
    return $resolved.Replace('\', '/')
}

function Assert-RootContent([string]$Path) {
    $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
    if (-not $wsl) { Fail 'wsl.exe is required for the root content gate' }
    $gate = Join-Path $Repo 'scripts\verify-proven-root.sh'
    if (-not (Test-Path -LiteralPath $gate)) {
        Fail ('missing root content gate: ' + $gate)
    }
    $wslGate = ConvertTo-WslPath $gate
    $wslImage = ConvertTo-WslPath $Path
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = (& $wsl.Source bash $wslGate $wslImage 2>&1) -join "`n"
        $gateExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    Log ('root content gate: ' + (($output -split "`n" | Where-Object { $_.Trim() }) -join ' | '))
    if ($gateExit -ne 0) { Fail 'root content gate rejected the image' }
}

function Get-Sha256At([string]$Path, [long]$Offset, [long]$Length) {
    $stream = [IO.File]::OpenRead($Path)
    try {
        if ($Offset -gt 0) { [void]$stream.Seek($Offset, [IO.SeekOrigin]::Begin) }
        $sha = [Security.Cryptography.SHA256]::Create()
        $buffer = New-Object byte[] (8MB)
        $remaining = $Length
        while ($remaining -gt 0) {
            $want = if ($buffer.Length -lt $remaining) { $buffer.Length } else { [int]$remaining }
            $read = $stream.Read($buffer, 0, $want)
            if ($read -le 0) { Fail ('unexpected EOF in ' + $Path) }
            [void]$sha.TransformBlock($buffer, 0, $read, $buffer, 0)
            $remaining -= $read
        }
        [void]$sha.TransformFinalBlock((New-Object byte[] 0), 0, 0)
        return ([BitConverter]::ToString($sha.Hash)).Replace('-', '').ToLowerInvariant()
    } finally {
        $stream.Close()
    }
}

function Copy-ImageRange([string]$Source, [long]$Offset, [long]$Length, [string]$Destination) {
    $input = [IO.File]::OpenRead($Source)
    $output = [IO.File]::Open($Destination, [IO.FileMode]::Create,
        [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        [void]$input.Seek($Offset, [IO.SeekOrigin]::Begin)
        $buffer = New-Object byte[] (16MB)
        $remaining = $Length
        while ($remaining -gt 0) {
            $want = if ($buffer.Length -lt $remaining) { $buffer.Length } else { [int]$remaining }
            $read = $input.Read($buffer, 0, $want)
            if ($read -le 0) { Fail 'unexpected EOF while extracting root extent' }
            $output.Write($buffer, 0, $read)
            $remaining -= $read
        }
    } finally {
        $input.Close()
        $output.Close()
    }
}

function Invoke-Tool([string]$File, [string[]]$Arguments, [string]$Tag, [int]$LimitSec = 1800) {
    $stdout = Join-Path $Work ($Tag + '.out.txt')
    $stderr = Join-Path $Work ($Tag + '.err.txt')
    $process = Start-Process -FilePath $File -ArgumentList $Arguments -WorkingDirectory $Work `
        -NoNewWindow -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if (-not $process.WaitForExit($LimitSec * 1000)) {
        try { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } catch {}
        Fail ($Tag + ' timed out')
    }
    $output = if (Test-Path -LiteralPath $stdout) {
        Get-Content -LiteralPath $stdout -Raw -Encoding Default
    } else { '' }
    $errorText = if (Test-Path -LiteralPath $stderr) {
        Get-Content -LiteralPath $stderr -Raw -Encoding Default
    } else { '' }
    return [pscustomobject]@{
        ExitCode = $process.ExitCode
        Output = $output
        Error = $errorText
    }
}

function Find-XmlAckLength([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    try {
        $count = if ($stream.Length -gt 4096) { 4096 } else { [int]$stream.Length }
        $bytes = New-Object byte[] $count
        [void]$stream.Read($bytes, 0, $count)
        $text = [Text.Encoding]::ASCII.GetString($bytes)
        if (-not $text.StartsWith('<?xml')) { return 0 }
        $end = $text.IndexOf('</data>')
        if ($end -lt 0) { Fail ('invalid fh_loader XML prefix in ' + $Path) }
        $prefix = $end + 7
        while ($prefix -lt $count -and ($bytes[$prefix] -eq 10 -or $bytes[$prefix] -eq 13)) {
            $prefix++
        }
        return $prefix
    } finally {
        $stream.Close()
    }
}

function Assert-Readback([string]$ExpectedPath, [string]$ReadbackPath) {
    $prefix = Find-XmlAckLength $ReadbackPath
    $available = (Get-Item -LiteralPath $ReadbackPath).Length - $prefix
    $expectedLength = (Get-Item -LiteralPath $ExpectedPath).Length
    if ($available -ne $expectedLength) {
        Fail ("readback length {0} != expected {1} after {2}-byte prefix" -f
            $available, $expectedLength, $prefix)
    }
    $expectedSha = (Get-FileHash -LiteralPath $ExpectedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $actualSha = Get-Sha256At $ReadbackPath $prefix $expectedLength
    if ($actualSha -ne $expectedSha) {
        Fail ("readback sha256 {0} != {1}" -f $actualSha, $expectedSha)
    }
    return [pscustomobject]@{
        sha256 = $actualSha
        bytes = $expectedLength
        xml_prefix_bytes = $prefix
    }
}

New-Item -ItemType Directory -Path $Work -Force | Out-Null
Set-Content -LiteralPath (Join-Path $Work 'write.log') -Value '' -Encoding UTF8

foreach ($tool in 'fh_loader.exe', 'QSaharaServer.exe', 'qcedlcmdhelper.exe') {
    if (-not (Test-Path -LiteralPath (Join-Path $ToolDir $tool))) {
        Fail ('missing EDL tool: ' + $tool)
    }
}
if (-not (Test-Path -LiteralPath $Image)) { Fail ('missing image: ' + $Image) }
if (-not (Test-Path -LiteralPath $ExtentsJson)) { Fail ('missing extents: ' + $ExtentsJson) }
if ((Get-Item -LiteralPath $Image).Length -ne $ExpectedSize) {
    Fail 'local root image size is not 16 GiB'
}
if (-not $SkipRootContentGate) {
    Assert-RootContent $Image
}

$imageSha = (Get-FileHash -LiteralPath $Image -Algorithm SHA256).Hash.ToLowerInvariant()
if ($ExpectedSha256 -and $imageSha -ne $ExpectedSha256.ToLowerInvariant()) {
    Fail ("local root image sha256 {0} != {1}" -f $imageSha, $ExpectedSha256)
}
Log ("image: {0} bytes sha256 {1}" -f $ExpectedSize, $imageSha)

$extentDoc = Get-Content -LiteralPath $ExtentsJson -Raw -Encoding UTF8 | ConvertFrom-Json
if ([long]$extentDoc.size -ne $ExpectedSize) { Fail 'extent table does not describe 16 GiB' }
if (@($extentDoc.extents).Count -ne 39) { Fail 'expected 39 root extents' }

$logical = [long]0
$physicalRanges = @()
foreach ($raw in $extentDoc.extents) {
    if (@($raw).Count -ne 4) { Fail 'extent entry does not have four fields' }
    $fileOff = [long]$raw[0]
    $physical = [long]$raw[1]
    $length = [long]$raw[2]
    if ($fileOff -ne $logical -or $physical % $SectorSize -or $length % $SectorSize -or $length -le 0) {
        Fail 'invalid or non-contiguous extent geometry'
    }
    $startLba = $UserdataFirstLba + [long]($physical / $SectorSize)
    $endLba = $startLba + [long]($length / $SectorSize) - 1
    if ($startLba -lt $UserdataFirstLba -or $endLba -gt $UserdataLastLba) {
        Fail ('extent outside userdata: {0}..{1}' -f $startLba, $endLba)
    }
    $physicalRanges += [pscustomobject]@{
        index = $physicalRanges.Count
        file_offset = $fileOff
        physical = $physical
        start_lba = $startLba
        sectors = [long]($length / $SectorSize)
        bytes = $length
    }
    $logical += $length
}
if ($logical -ne $ExpectedSize) { Fail 'extents do not cover the image' }
Log ('extent table: {0} extents, {1} bytes' -f $physicalRanges.Count, $logical)

$com = Get-EdlPort
if (-not $com) {
    Log ("waiting for 9008 up to {0}s" -f $TimeoutSec)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while (-not $com -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $com = Get-EdlPort
    }
}
if (-not $com) { Fail 'no 9008 port' }
Log ('9008 on ' + $com)

if (-not $SkipSahara) {
    $saharaArgs = @(
        '-p', "\\.\$com",
        '-s', "36:$Devprg\multi_image_qti.mbn",
        '-s', "37:$Devprg\multi_image.mbn",
        '-s', "21:$Devprg\xbl_sc.elf",
        '-s', "60:$Devprg\signed_firmware_soc_view.elf",
        '-s', "59:$Devprg\sequencer_ram.elf",
        '-s', "61:$Devprg\tme_config.elf",
        '-s', "13:$Devprg\prog_firehose_ddr.elf",
        '-s', "38:$Devprg\xbl_config_devprg.elf"
    )
    $sahara = Invoke-Tool (Join-Path $ToolDir 'QSaharaServer.exe') $saharaArgs 'sahara' 180
    $saharaText = $sahara.Output + "`n" + $sahara.Error
    if ($saharaText -notmatch 'Successfully uploaded all images|Sahara protocol completed') {
        Fail 'Sahara upload failed'
    }
    Log 'Sahara: programmer loaded'
    Start-Sleep -Seconds 2
    $com = Get-EdlPort
    if (-not $com) { Fail '9008 disappeared after Sahara' }
}

if (-not $SkipConfigure) {
    $configureXml = Join-Path $Work 'configure.xml'
    Set-Content -LiteralPath $configureXml -Encoding ASCII `
        -Value '<?xml version="1.0" encoding="UTF-8" ?><data><configure MemoryName="ufs" Verbose="0" AlwaysValidate="0" MaxDigestTableSizeInBytes="8192" MaxPayloadSizeToTargetInBytes="1048576" ZlpAwareHost="1" SkipStorageInit="0" Oem="ZTE"/></data>'
    $configure = Invoke-Tool (Join-Path $ToolDir 'qcedlcmdhelper.exe') `
        @('-p', $com, '-m', 'xml', '-f', $configureXml) 'configure' 60
    $configureText = $configure.Output + "`n" + $configure.Error
    if ($configureText -match "Tool doesn't come from ZTE") { Fail 'ZTE configure rejected' }
    if ($configureText -notmatch 'ACK') { Fail 'configure produced no ACK' }
    Log 'configure: ZTE/UFS ACK'
}

if ($PreflightOnly) {
    $first = $physicalRanges[0]
    $readXml = Join-Path $Work 'preflight-read.xml'
    $readFile = 'preflight-first.bin'
    ('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="{5}" physical_partition_number="{4}" label="{3}" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f
        $SectorSize, $first.start_lba, 1, $Label, $Lun, $readFile) |
        Set-Content -LiteralPath $readXml -Encoding ASCII
    $read = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
        "--port=\\.\$com", '--memoryname=ufs', "--search_path=$Work",
        "--sendxml=$readXml", "--mainoutputdir=$Work", '--skip_config',
        '--noprompt', '--convertprogram2read'
    ) 'preflight-read' 120
    if (($read.Output + $read.Error) -notmatch 'Finished Successfully|All Finished') {
        Fail 'preflight read failed'
    }
    $readPath = Join-Path $Work $readFile
    if (-not (Test-Path -LiteralPath $readPath)) { Fail 'preflight read produced no file' }
    $expectedFirst = Get-Sha256At $Image 0 $SectorSize
    $actualFirst = Get-Sha256At $readPath (Find-XmlAckLength $readPath) $SectorSize
    $report = [ordered]@{
        timestamp = $Stamp
        image_sha256 = $imageSha
        image_bytes = $ExpectedSize
        extents = $physicalRanges.Count
        first_extent_lba = $first.start_lba
        first_block_sha256_expected = $expectedFirst
        first_block_sha256_actual = $actualFirst
        partition_write = $false
        status = $(if ($expectedFirst -eq $actualFirst) { 'match' } else { 'mismatch' })
    }
    $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
    Log ('preflight: expected {0}, actual {1}' -f $expectedFirst, $actualFirst)
    Log ('report: ' + $ReportPath)
    exit $(if ($expectedFirst -eq $actualFirst) { 0 } else { 2 })
}

$results = @()
foreach ($extent in $physicalRanges) {
    $tag = 'extent-{0:D2}' -f $extent.index
    $sourcePart = Join-Path $Work ($tag + '.img')
    $readPart = Join-Path $Work ($tag + '.readback.bin')
    Log ("{0}/{1}: LBA {2}, {3} sectors, file offset {4}" -f
        ($extent.index + 1), $physicalRanges.Count, $extent.start_lba,
        $extent.sectors, $extent.file_offset)
    Copy-ImageRange $Image $extent.file_offset $extent.bytes $sourcePart
    $sourceSha = (Get-FileHash -LiteralPath $sourcePart -Algorithm SHA256).Hash.ToLowerInvariant()

    $programXml = Join-Path $Work ($tag + '.program.xml')
    ('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="{5}" physical_partition_number="{4}" label="{3}" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f
        $SectorSize, $extent.start_lba, $extent.sectors, $Label, $Lun,
        (Split-Path -Leaf $sourcePart)) |
        Set-Content -LiteralPath $programXml -Encoding ASCII

    $program = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
        "--port=\\.\$com", '--memoryname=ufs', "--search_path=$Work",
        "--sendxml=$programXml", "--mainoutputdir=$Work", '--skip_config',
        '--showpercentagecomplete', '--noprompt'
    ) ($tag + '-program')
    $programText = $program.Output + "`n" + $program.Error
    if ($programText -notmatch 'Finished Successfully|All Finished') {
        Fail ($tag + ': program failed')
    }
    Log ($tag + ': written')

    $verifyXml = Join-Path $Work ($tag + '.verify.xml')
    ('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="{5}" physical_partition_number="{4}" label="{3}" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f
        $SectorSize, $extent.start_lba, $extent.sectors, $Label, $Lun,
        (Split-Path -Leaf $readPart)) |
        Set-Content -LiteralPath $verifyXml -Encoding ASCII
    $verify = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
        "--port=\\.\$com", '--memoryname=ufs', "--search_path=$Work",
        "--sendxml=$verifyXml", "--mainoutputdir=$Work", '--skip_config',
        '--noprompt', '--convertprogram2read'
    ) ($tag + '-verify')
    $verifyText = $verify.Output + "`n" + $verify.Error
    if ($verifyText -notmatch 'Finished Successfully|All Finished') {
        Fail ($tag + ': verify read failed')
    }
    $check = Assert-Readback $sourcePart $readPart
    if ($check.sha256 -ne $sourceSha) { Fail ($tag + ': readback mismatch') }
    Log ($tag + ': readback match sha256 ' + $check.sha256)
    $results += [pscustomobject]@{
        index = $extent.index
        start_lba = $extent.start_lba
        sectors = $extent.sectors
        bytes = $extent.bytes
        file_offset = $extent.file_offset
        sha256 = $check.sha256
        xml_prefix_bytes = $check.xml_prefix_bytes
    }

    if (-not $KeepWork) {
        Remove-Item -LiteralPath $sourcePart, $readPart -Force -ErrorAction SilentlyContinue
    }
}

$firstLba = $physicalRanges[0].start_lba
$readXml = Join-Path $Work 'hfs-signature-read.xml'
$signatureFile = 'hfs-signature.bin'
('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="{5}" physical_partition_number="{4}" label="{3}" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f
    $SectorSize, $firstLba, 1, $Label, $Lun, $signatureFile) |
    Set-Content -LiteralPath $readXml -Encoding ASCII
$signature = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
    "--port=\\.\$com", '--memoryname=ufs', "--search_path=$Work",
    "--sendxml=$readXml", "--mainoutputdir=$Work", '--skip_config',
    '--noprompt', '--convertprogram2read'
) 'hfs-signature' 120
if (($signature.Output + $signature.Error) -notmatch 'Finished Successfully|All Finished') {
    Fail 'HFS signature read failed'
}
$signaturePath = Join-Path $Work $signatureFile
$prefix = Find-XmlAckLength $signaturePath
$stream = [IO.File]::OpenRead($signaturePath)
try {
    [void]$stream.Seek($prefix + 1024, [IO.SeekOrigin]::Begin)
    $magic = New-Object byte[] 2
    if ($stream.Read($magic, 0, 2) -ne 2) { Fail 'short HFS signature read' }
} finally {
    $stream.Close()
}
$signatureText = [Text.Encoding]::ASCII.GetString($magic)
if ($signatureText -ne 'HX' -and $signatureText -ne 'H+') {
    Fail ("post-write HFS signature missing: '{0}'" -f $signatureText)
}
Log ('HFS signature: ' + $signatureText)

if (-not $NoReboot) {
    $resetXml = Join-Path $Work 'reset.xml'
    Set-Content -LiteralPath $resetXml -Encoding ASCII `
        -Value '<?xml version="1.0" ?><data><power value="reset"/></data>'
    $reset = Invoke-Tool (Join-Path $ToolDir 'qcedlcmdhelper.exe') `
        @('-p', $com, '-m', 'xml', '-f', $resetXml) 'reset' 60
    if (($reset.Output + $reset.Error) -notmatch 'ACK') { Fail 'reset ACK missing' }
    Log 'reset ACK; device is booting the restored Route A root'
}

$report = [ordered]@{
    timestamp = $Stamp
    image = $Image
    image_sha256 = $imageSha
    image_bytes = $ExpectedSize
    extents_json = $ExtentsJson
    userdata_first_lba = $UserdataFirstLba
    userdata_last_lba = $UserdataLastLba
    extent_count = $physicalRanges.Count
    hfs_signature = $signatureText
    extents = $results
    reset = -not [bool]$NoReboot
    status = 'verified'
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
Log ('PASS all {0} extents verified; report {1}' -f $results.Count, $ReportPath)
