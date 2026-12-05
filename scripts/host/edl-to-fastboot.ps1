#requires -Version 5.1
<#
  Transition an NX741J from Qualcomm 9008 to the bootloader fastboot UI.

  This script only uploads the signed Qualcomm device programmer and sends
  "power reset_to_fastboot". It never programs, erases, or writes a partition.
#>
param(
    [string]$ProgrammerDir = 'E:\default-workspace\_tmp\edlbf',
    [string]$ToolDir = 'E:\default-workspace\_tmp\edl-tools',
    [string]$Fastboot = 'E:\default-workspace\tools\platform-tools\fastboot.exe',
    [int]$TimeoutSec = 120
)

$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $Repo ('out\proven-route\edl-to-fastboot\' + $Stamp)
$Report = Join-Path $OutDir 'report.json'

function Log([string]$Message) {
    Write-Output ('[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message)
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

function Get-FastbootDevices {
    return @(& $Fastboot devices 2>&1 |
        Where-Object { $_ -match '\S' -and $_ -notmatch '^< waiting' })
}

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$inputFiles = @(
    'multi_image_qti.mbn',
    'multi_image.mbn',
    'xbl_sc.elf',
    'signed_firmware_soc_view.elf',
    'sequencer_ram.elf',
    'tme_config.elf',
    'prog_firehose_ddr.elf',
    'xbl_config_devprg.elf'
)
foreach ($name in $inputFiles) {
    $path = Join-Path $ProgrammerDir $name
    if (-not (Test-Path -LiteralPath $path)) {
        Fail ('missing programmer input: ' + $path)
    }
}
foreach ($name in 'QSaharaServer.exe', 'qcedlcmdhelper.exe') {
    $path = Join-Path $ToolDir $name
    if (-not (Test-Path -LiteralPath $path)) {
        Fail ('missing EDL tool: ' + $path)
    }
}
if (-not (Test-Path -LiteralPath $Fastboot)) {
    Fail ('missing fastboot: ' + $Fastboot)
}

$already = Get-FastbootDevices
if ($already.Count -eq 1) {
    Log ('already in fastboot: ' + $already[0])
    $result = [ordered]@{
        timestamp = $Stamp
        action = 'none'
        mode = 'fastboot'
        partition_write = $false
        fastboot = $already[0]
        status = 'fastboot-ready'
    }
    $result | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath $Report -Encoding UTF8
    Log ('report: ' + $Report)
    exit 0
}

$com = Get-EdlPort
if (-not $com) {
    Fail 'no Qualcomm 9008 port'
}
Log ('9008 on ' + $com)

$sahara = Join-Path $ToolDir 'QSaharaServer.exe'
$saharaOut = Join-Path $OutDir 'sahara.out.txt'
$saharaErr = Join-Path $OutDir 'sahara.err.txt'
$saharaArgs = @(
    '-p', "\\.\$com",
    '-s', ('36:' + (Join-Path $ProgrammerDir 'multi_image_qti.mbn')),
    '-s', ('37:' + (Join-Path $ProgrammerDir 'multi_image.mbn')),
    '-s', ('21:' + (Join-Path $ProgrammerDir 'xbl_sc.elf')),
    '-s', ('60:' + (Join-Path $ProgrammerDir 'signed_firmware_soc_view.elf')),
    '-s', ('59:' + (Join-Path $ProgrammerDir 'sequencer_ram.elf')),
    '-s', ('61:' + (Join-Path $ProgrammerDir 'tme_config.elf')),
    '-s', ('13:' + (Join-Path $ProgrammerDir 'prog_firehose_ddr.elf')),
    '-s', ('38:' + (Join-Path $ProgrammerDir 'xbl_config_devprg.elf'))
)
Log 'uploading Sahara device programmer'
$p = Start-Process -FilePath $sahara -ArgumentList $saharaArgs `
    -WindowStyle Hidden -Wait -PassThru `
    -RedirectStandardOutput $saharaOut -RedirectStandardError $saharaErr
$saharaText = ''
if (Test-Path -LiteralPath $saharaOut) {
    $saharaText = Get-Content -LiteralPath $saharaOut -Raw -Encoding Default
}
if ($p.ExitCode -ne 0 -or
    $saharaText -notmatch 'Successfully uploaded all images|Sahara protocol completed') {
    Fail ('Sahara upload failed; see ' + $OutDir)
}
Log 'Sahara programmer loaded'
Start-Sleep -Seconds 2
$com = Get-EdlPort
if (-not $com) {
    Fail '9008 port disappeared after Sahara'
}

$resetXml = Join-Path $OutDir 'reset-to-fastboot.xml'
'<?xml version="1.0" encoding="UTF-8" ?><data><power value="reset_to_fastboot"/></data>' |
    Set-Content -LiteralPath $resetXml -Encoding ASCII
$cmdOut = Join-Path $OutDir 'reset.out.txt'
$cmdErr = Join-Path $OutDir 'reset.err.txt'
Log 'sending power reset_to_fastboot'
$cmd = Start-Process -FilePath (Join-Path $ToolDir 'qcedlcmdhelper.exe') `
    -ArgumentList @('-p', $com, '-m', 'xml', '-f', $resetXml) `
    -WindowStyle Hidden -Wait -PassThru `
    -RedirectStandardOutput $cmdOut -RedirectStandardError $cmdErr
$cmdText = ''
if (Test-Path -LiteralPath $cmdOut) {
    $cmdText = Get-Content -LiteralPath $cmdOut -Raw -Encoding Default
}
if ($cmd.ExitCode -ne 0 -or $cmdText -notmatch 'ACK') {
    Fail ('reset_to_fastboot did not report ACK; see ' + $OutDir)
}
Log 'reset_to_fastboot ACK'

$deadline = (Get-Date).AddSeconds($TimeoutSec)
$devices = @()
while ((Get-Date) -lt $deadline) {
    $devices = Get-FastbootDevices
    if ($devices.Count -eq 1) { break }
    if ($devices.Count -gt 1) {
        Fail 'more than one fastboot device'
    }
    Start-Sleep -Seconds 2
}
if ($devices.Count -ne 1) {
    Fail ('no fastboot device after ' + $TimeoutSec + 's')
}

$result = [ordered]@{
    timestamp = $Stamp
    action = 'reset_to_fastboot'
    mode = 'fastboot'
    partition_write = $false
    programmer_dir = $ProgrammerDir
    fastboot = $devices[0]
    status = 'fastboot-ready'
}
$result | ConvertTo-Json -Depth 5 |
    Set-Content -LiteralPath $Report -Encoding UTF8
Log ('fastboot ready: ' + $devices[0])
Log ('report: ' + $Report)
