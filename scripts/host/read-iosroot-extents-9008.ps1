#requires -Version 5.1
<#
  Read the pinned 16 GiB root through its 39 userdata extents.

  This diagnostic tool performs Firehose reads only. It never programs,
  erases, resets, or changes GPT, boot_a, efisp, or userdata.
#>
param(
    [Parameter(Mandatory = $true)][string]$ExtentsJson,
    [string]$OutImage = '',
    [long]$ExpectedSize = 17179869184,
    [long]$UserdataFirstLba = 4875048,
    [long]$UserdataLastLba = 248838138,
    [int]$Lun = 0,
    [string]$Label = 'userdata',
    [int]$TimeoutSec = 300,
    [switch]$SkipSahara,
    [switch]$SkipConfigure,
    # Larger Firehose payloads cut USB round trips per extent; the script falls
    # back to 1 MiB when the devprg NAKs the requested size.
    [int]$MaxPayloadBytes = 1048576
)

$ErrorActionPreference = 'Stop'
$SectorSize = 4096
$Devprg = 'E:\default-workspace\_tmp\edlbf'
$ToolDir = 'E:\default-workspace\_tmp\edl-tools'
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Work = Join-Path $Repo ('out\proven-route\root-extent-read-' + $Stamp)
if (-not $OutImage) {
    $OutImage = Join-Path $Repo ('out\proven-route\postboot-correct-hfs-' + $Stamp + '.img')
}
$ReportPath = Join-Path $Work 'report.json'

function Log([string]$Message) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message
    Write-Output $line
    Add-Content -LiteralPath (Join-Path $Work 'read.log') -Value $line -Encoding UTF8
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
    # Start-Process -PassThru with redirected streams can leave ExitCode null
    # even after a timed WaitForExit; refresh, then fall back to the success line.
    try { $process.WaitForExit() } catch {}
    try { $process.Refresh() } catch {}
    $exitCode = $process.ExitCode
    if ($null -eq $exitCode) {
        $seen = if (Test-Path -LiteralPath $stdout) { Get-Content -LiteralPath $stdout -Raw -Encoding Default } else { '' }
        $exitCode = if ($seen -match 'All Finished Successfully|Finished Successfully') { 0 } else { 1 }
    }
    return [pscustomobject]@{
        ExitCode = $exitCode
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

function Copy-NormalizedRange(
    [string]$Source,
    [IO.FileStream]$Destination,
    [long]$DestinationOffset,
    [long]$ExpectedLength
) {
    $prefix = Find-XmlAckLength $Source
    $available = (Get-Item -LiteralPath $Source).Length - $prefix
    if ($available -ne $ExpectedLength) {
        Fail ("read length {0} != expected {1} after {2}-byte XML prefix" -f
            $available, $ExpectedLength, $prefix)
    }
    $sourceStream = [IO.File]::OpenRead($Source)
    try {
        [void]$Destination.Seek($DestinationOffset, [IO.SeekOrigin]::Begin)
        [void]$sourceStream.Seek($prefix, [IO.SeekOrigin]::Begin)
        $buffer = New-Object byte[] (16MB)
        $remaining = $ExpectedLength
        while ($remaining -gt 0) {
            $want = if ($buffer.Length -lt $remaining) { $buffer.Length } else { [int]$remaining }
            $read = $sourceStream.Read($buffer, 0, $want)
            if ($read -le 0) { Fail 'short source read while assembling root image' }
            $Destination.Write($buffer, 0, $read)
            $remaining -= $read
        }
    } finally {
        $sourceStream.Close()
    }
    return $prefix
}

New-Item -ItemType Directory -Path $Work -Force | Out-Null
Set-Content -LiteralPath (Join-Path $Work 'read.log') -Value '' -Encoding UTF8
New-Item -ItemType Directory -Path (Split-Path -Parent $OutImage) -Force | Out-Null
if (Test-Path -LiteralPath $OutImage) { Fail ('refusing to overwrite ' + $OutImage) }

foreach ($tool in 'fh_loader.exe', 'QSaharaServer.exe', 'qcedlcmdhelper.exe') {
    if (-not (Test-Path -LiteralPath (Join-Path $ToolDir $tool))) {
        Fail ('missing EDL tool: ' + $tool)
    }
}
if (-not (Test-Path -LiteralPath $ExtentsJson)) { Fail ('missing extents: ' + $ExtentsJson) }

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
    if ($fileOff -ne $logical -or $physical % $SectorSize -or
        $length -le 0 -or $length % $SectorSize) {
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
    $payloadArg = $MaxPayloadBytes
    $buildConfigure = {
        param([int]$Bytes)
        '<?xml version="1.0" encoding="UTF-8" ?><data><configure MemoryName="ufs" Verbose="0" AlwaysValidate="0" MaxDigestTableSizeInBytes="8192" MaxPayloadSizeToTargetInBytes="{0}" ZlpAwareHost="1" SkipStorageInit="0" Oem="ZTE"/></data>' -f $Bytes
    }
    Set-Content -LiteralPath $configureXml -Encoding ASCII -Value (& $buildConfigure $payloadArg)
    $configure = Invoke-Tool (Join-Path $ToolDir 'qcedlcmdhelper.exe') `
        @('-p', $com, '-m', 'xml', '-f', $configureXml) 'configure' 60
    $configureText = $configure.Output + "`n" + $configure.Error
    if ($configureText -notmatch 'ACK' -and $payloadArg -gt 1048576) {
        Log ("configure NAK at {0} B payload; retrying at 1048576" -f $payloadArg)
        $payloadArg = 1048576
        Set-Content -LiteralPath $configureXml -Encoding ASCII -Value (& $buildConfigure $payloadArg)
        $configure = Invoke-Tool (Join-Path $ToolDir 'qcedlcmdhelper.exe') `
            @('-p', $com, '-m', 'xml', '-f', $configureXml) 'configure' 60
        $configureText = $configure.Output + "`n" + $configure.Error
    }
    if ($configureText -notmatch 'ACK') { Fail 'configure produced no ACK' }
    Log ("configure: ZTE/UFS ACK, MaxPayloadSizeToTargetInBytes={0}" -f $payloadArg)
}

$target = [IO.File]::Open($OutImage, [IO.FileMode]::CreateNew,
    [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
    $target.SetLength($ExpectedSize)

    $results = @()
    foreach ($extent in $physicalRanges) {
        $tag = 'extent-{0:D2}' -f $extent.index
        $workName = $tag + '.work.bin'
        $readPart = Join-Path $Work $workName
        $readXml = Join-Path $Work ($tag + '.read.xml')
        ('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="{5}" physical_partition_number="{4}" label="{3}" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f
            $SectorSize, $extent.start_lba, $extent.sectors, $Label, $Lun, $workName) |
            Set-Content -LiteralPath $readXml -Encoding ASCII

        Log ("{0}/{1}: LBA {2}, {3} sectors, file offset {4}" -f
            ($extent.index + 1), $physicalRanges.Count, $extent.start_lba,
            $extent.sectors, $extent.file_offset)
        $read = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
            "--port=\\.\$com", '--memoryname=ufs', "--search_path=$Work",
            "--sendxml=$readXml", "--mainoutputdir=$Work", '--skip_config',
            '--noprompt', '--convertprogram2read'
        ) $tag
        $readText = $read.Output + "`n" + $read.Error
        if ($readText -notmatch 'Finished Successfully|All Finished') {
            Fail ($tag + ': read failed')
        }
        if (-not (Test-Path -LiteralPath $readPart)) { Fail ($tag + ': read produced no file') }
        $prefix = Copy-NormalizedRange $readPart $target $extent.file_offset $extent.bytes
        [void]$target.Flush()
        Log ($tag + ': assembled')
        $results += [pscustomobject]@{
            index = $extent.index
            start_lba = $extent.start_lba
            sectors = $extent.sectors
            bytes = $extent.bytes
            file_offset = $extent.file_offset
            xml_prefix_bytes = $prefix
        }
        Remove-Item -LiteralPath $readPart -Force
    }
} finally {
    $target.Close()
}

$imageSha = (Get-FileHash -LiteralPath $OutImage -Algorithm SHA256).Hash.ToLowerInvariant()
$report = [ordered]@{
    timestamp = $Stamp
    operation = 'read-only'
    image = $OutImage
    image_sha256 = $imageSha
    image_bytes = $ExpectedSize
    extents_json = $ExtentsJson
    userdata_first_lba = $UserdataFirstLba
    userdata_last_lba = $UserdataLastLba
    extent_count = $physicalRanges.Count
    extents = $results
    device_written = $false
    status = 'read-verified-by-read'
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
Log ('PASS read {0} extents; image sha256 {1}' -f $results.Count, $imageSha)
Log ('report: ' + $ReportPath)
