<#
.SYNOPSIS
  Read the persistent NXLOG region (ShengUfs log window) over 9008 and decode it.

.DESCRIPTION
  ShengUfs opens its log window at the LAST 32 MiB of userdata when the payload command
  line carries sheng-log=1 (kLogReserveBlocks = 8192 blocks of 4096). The kernel writes
  the NXLOG v1 header plus a boot record, and the panic hook appends the RAM console ring.
  This script reads that window with fh_loader and hands the bytes to
  scripts/read-route-log.py --log-region, so a panic is readable without a UART.

  The device must already be in 9008 (Sahara is run unless -SkipSahara).

.EXAMPLE
  .\read-nxlog-9008.ps1
  .\read-nxlog-9008.ps1 -SkipSahara -SkipConfigure     # programmer already resident
  .\read-nxlog-9008.ps1 -Out E:\...\_tmp\nxlog-region.bin
#>
#Requires -Version 5.1
param(
    [string]$Port = '',
    [long]$UserdataLastLba = 248838138,
    [int]$Blocks = 8192,
    [int]$SectorSize = 4096,
    [string]$Out = '',
    [switch]$SkipSahara,
    [switch]$SkipConfigure
)
$ErrorActionPreference = 'Stop'
$ToolDir = 'E:\default-workspace\_tmp\edl-tools'
$Devprg = 'E:\default-workspace\_tmp\edlbf'
$Repo = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Work = Join-Path $Repo ('out\proven-route\nxlog-read-' + $Stamp)
New-Item -ItemType Directory -Path $Work -Force | Out-Null
if (-not $Out) { $Out = Join-Path $Work 'nxlog-region.bin' }

function Log([string]$Message) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message
    Write-Output $line
    Add-Content -LiteralPath (Join-Path $Work 'read.log') -Value $line -Encoding UTF8
}

function Get-EdlPort {
    $props = Get-ItemProperty 'HKLM:\HARDWARE\DEVICEMAP\SERIALCOMM' -ErrorAction SilentlyContinue
    if (-not $props) { return '' }
    foreach ($name in $props.PSObject.Properties.Name) {
        if ($name -match 'QCUSB' -and $props.$name -match 'COM\d+') { return $Matches[0] }
    }
    return ''
}

function Invoke-Tool([string]$File, [string[]]$Arguments, [string]$Tag, [int]$Seconds) {
    $o = Join-Path $Work ($Tag + '.out.txt'); $e = Join-Path $Work ($Tag + '.err.txt')
    $p = Start-Process -FilePath $File -ArgumentList $Arguments -WorkingDirectory $Work `
        -NoNewWindow -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    if (-not $p.WaitForExit($Seconds * 1000)) { Stop-Process -Id $p.Id -Force; throw "$Tag timed out" }
    try { $p.WaitForExit() } catch {}
    $text = ''
    if (Test-Path $o) { $text += (Get-Content $o -Raw) }
    if (Test-Path $e) { $text += (Get-Content $e -Raw) }
    return $text
}

if (-not $Port) { $Port = Get-EdlPort }
if (-not $Port) { throw 'no 9008 port found (expected Qualcomm HS-USB QDLoader 9008)' }
Log ('port: ' + $Port)

if (-not $SkipSahara) {
    $sahara = Invoke-Tool (Join-Path $ToolDir 'QSaharaServer.exe') @(
        '-p', "\\.\$Port",
        '-s', "36:$Devprg\multi_image_qti.mbn",
        '-s', "37:$Devprg\multi_image.mbn",
        '-s', "21:$Devprg\xbl_sc.elf",
        '-s', "60:$Devprg\signed_firmware_soc_view.elf",
        '-s', "59:$Devprg\sequencer_ram.elf",
        '-s', "61:$Devprg\tme_config.elf",
        '-s', "13:$Devprg\prog_firehose_ddr.elf",
        '-s', "38:$Devprg\xbl_config_devprg.elf"
    ) 'sahara' 180
    if ($sahara -notmatch 'Successfully uploaded all images|Sahara protocol completed') {
        throw 'Sahara upload failed (is the device already in Firehose? try -SkipSahara)'
    }
    Log 'sahara: programmer loaded'
    Start-Sleep -Seconds 2
    $Port = Get-EdlPort
}

if (-not $SkipConfigure) {
    $configureXml = Join-Path $Work 'configure.xml'
    Set-Content -LiteralPath $configureXml -Encoding ASCII -Value '<?xml version="1.0" encoding="UTF-8" ?><data><configure MemoryName="ufs" Verbose="0" AlwaysValidate="0" MaxDigestTableSizeInBytes="8192" MaxPayloadSizeToTargetInBytes="1048576" ZlpAwareHost="1" SkipStorageInit="0" Oem="ZTE"/></data>'
    $configure = Invoke-Tool (Join-Path $ToolDir 'qcedlcmdhelper.exe') @('-p', $Port, '-m', 'xml', '-f', $configureXml) 'configure' 60
    if ($configure -notmatch 'ACK') { throw 'configure produced no ACK' }
    Log 'configure: ZTE/UFS ACK'
}

$firstLba = $UserdataLastLba + 1 - $Blocks
Log ("log window: LBA {0}..{1} ({2} blocks = {3} MiB)" -f $firstLba, $UserdataLastLba, $Blocks, ($Blocks * $SectorSize / 1MB))
$readXml = Join-Path $Work 'read-nxlog.xml'
('<?xml version="1.0" ?><data><program SECTOR_SIZE_IN_BYTES="{0}" filename="nxlog-region.bin" physical_partition_number="0" label="userdata" start_sector="{1}" num_partition_sectors="{2}" /></data>' -f $SectorSize, $firstLba, $Blocks) |
    Set-Content -LiteralPath $readXml -Encoding ASCII
$read = Invoke-Tool (Join-Path $ToolDir 'fh_loader.exe') @(
    "--port=\\.\$Port", '--memoryname=ufs', "--search_path=$Work",
    "--sendxml=$readXml", "--mainoutputdir=$Work", '--skip_config',
    '--noprompt', '--convertprogram2read'
) 'read' 600
if ($read -notmatch 'Finished Successfully|All Finished') { throw 'fh_loader read failed' }
$raw = Join-Path $Work 'nxlog-region.bin'
if (-not (Test-Path $raw)) { throw 'read produced no file' }
if ([System.IO.Path]::GetFullPath($raw) -ne [System.IO.Path]::GetFullPath($Out)) { Copy-Item -LiteralPath $raw -Destination $Out -Force }
Log ('wrote ' + $Out + ' ' + (Get-Item $Out).Length + ' B')
$head = [System.IO.File]::ReadAllBytes($Out)[0..3]
if ([char]$head[0] -ne 'N') {
    Log 'no NXLOG magic: the log window was never written (sheng-log=1 missing or root never published)'
}
$py = 'C:\Users\MengHanYooo\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
& $py (Join-Path $Repo 'scripts\read-route-log.py') --log-region $Out --out (Join-Path $Work 'decoded')
Log ('decoded under ' + (Join-Path $Work 'decoded'))
