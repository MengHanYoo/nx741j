param(
    [long]$StartLba = 5743400,
    [string]$Port = '',
    [switch]$SkipSahara,
    [switch]$SkipConfigure,
    # Firehose MaxPayloadSizeToTargetInBytes; the transport is dominated by
    # per-command round trips, so this is the main throughput knob.
    [int]$MaxPayloadBytes = 1048576,
    [switch]$KeepWork
)
<#
ufs-bench-9008.ps1 - sequential UFS read baseline over the Firehose (9008) transport.

This measures the USB + Firehose path against a read-only region of the installed root
image, NOT the ShengUfs kernel driver. Every case issues N sequential <read> tags in one
fh_loader invocation; the invocation's final "Overall to target" line is the elapsed
time, so per-read Firehose command latency is included and reported as IOPS.

The kernel-path benchmark needs native-ufs-bench in a rebuilt kernel; see
docs/UFS-AUDIT-2026-12-06.md.
#>
$ErrorActionPreference = 'Stop'
$ToolDir = 'E:\default-workspace\_tmp\edl-tools'
$Devprg = 'E:\default-workspace\_tmp\edlbf'
$Repo = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j'
$Work = Join-Path $Repo ('out\proven-route\ufs-bench-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $Work -Force | Out-Null
$sector = 4096

function Write-Log([string]$Message) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message
    Write-Output $line
    Add-Content -LiteralPath (Join-Path $Work 'bench.log') -Value $line -Encoding UTF8
}

function Get-EdlPort {
    $props = Get-ItemProperty 'HKLM:\HARDWARE\DEVICEMAP\SERIALCOMM' -ErrorAction SilentlyContinue
    if (-not $props) { return '' }
    foreach ($name in $props.PSObject.Properties.Name) {
        if ($name -match 'QCUSB' -and $props.$name -match 'COM\d+') { return $Matches[0] }
    }
    return ''
}

function Run([string]$File, [string[]]$Arguments, [string]$Tag, [int]$Seconds) {
    $out = Join-Path $Work ($Tag + '.out.txt')
    $err = Join-Path $Work ($Tag + '.err.txt')
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $File -ArgumentList $Arguments -WorkingDirectory $Work `
        -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    if (-not $p.WaitForExit($Seconds * 1000)) { Stop-Process -Id $p.Id -Force; throw "$Tag timed out" }
    try { $p.WaitForExit() } catch {}
    $sw.Stop()
    $text = ''
    if (Test-Path $out) { $text += (Get-Content $out -Raw) }
    if (Test-Path $err) { $text += (Get-Content $err -Raw) }
    return [pscustomobject]@{ Text = $text; Seconds = $sw.Elapsed.TotalSeconds; Tag = $Tag }
}

if (-not $Port) { $Port = Get-EdlPort }
if (-not $Port) { throw 'no 9008 port found (expected Qualcomm HS-USB QDLoader 9008)' }
Write-Log ('port: ' + $Port)

if (-not $SkipSahara) {
    $sahara = Run (Join-Path $ToolDir 'QSaharaServer.exe') @(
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
    if ($sahara.Text -notmatch 'Successfully uploaded all images|Sahara protocol completed') {
        Write-Log 'Sahara upload failed'
        throw 'Sahara upload failed'
    }
    Write-Log 'sahara: programmer loaded'
    Start-Sleep -Seconds 2
}

if (-not $SkipConfigure) {
    $configureXml = Join-Path $Work 'configure.xml'
    Set-Content -LiteralPath $configureXml -Encoding ASCII -Value ('<?xml version="1.0" encoding="UTF-8" ?><data><configure MemoryName="ufs" Verbose="0" AlwaysValidate="0" MaxDigestTableSizeInBytes="8192" MaxPayloadSizeToTargetInBytes="{0}" ZlpAwareHost="1" SkipStorageInit="0" Oem="ZTE"/></data>' -f $MaxPayloadBytes)
    $configure = Run (Join-Path $ToolDir 'qcedlcmdhelper.exe') @('-p', $Port, '-m', 'xml', '-f', $configureXml) 'configure' 60
    if ($configure.Text -notmatch 'ACK') { throw 'configure produced no ACK' }
    Write-Log 'configure: ZTE/UFS ACK'
}

$cases = @(
    [pscustomobject]@{ Name = '4KiB';  Bytes = 4096;    Rounds = 256 },
    [pscustomobject]@{ Name = '64KiB'; Bytes = 65536;   Rounds = 64 },
    [pscustomobject]@{ Name = '1MiB';  Bytes = 1048576; Rounds = 16 }
)

$results = @()
$lba = $StartLba
foreach ($case in $cases) {
    $sectors = [long]($case.Bytes / $sector)
    $xml = Join-Path $Work ('read-' + $case.Name + '.xml')
    $parts = @('<?xml version="1.0" ?><data>')
    $offset = $lba
    for ($i = 0; $i -lt $case.Rounds; $i++) {
        $file = 'bench-{0}-{1}.bin' -f $case.Name, $i
        $parts += ('<read SECTOR_SIZE_IN_BYTES="{0}" filename="{1}" physical_partition_number="0" label="userdata" start_sector="{2}" num_partition_sectors="{3}" />' -f $sector, $file, $offset, $sectors)
        $offset += $sectors
    }
    $parts += '</data>'
    Set-Content -LiteralPath $xml -Encoding ASCII -Value ($parts -join '')

    $run = Run (Join-Path $ToolDir 'fh_loader.exe') @(
        "--port=\\.\$Port", '--memoryname=ufs', "--search_path=$Work",
        "--sendxml=$xml", "--mainoutputdir=$Work", '--skip_config',
        '--noprompt', '--convertprogram2read'
    ) ('read-' + $case.Name) 900
    if ($run.Text -notmatch 'All Finished Successfully|Finished Successfully') {
        Write-Log ($case.Name + ': read failed')
        throw ($case.Name + ' read failed')
    }

    $matches = [regex]::Matches($run.Text, 'Overall (?:to|from) target\s+([\d.]+)\s+seconds')
    $seconds = if ($matches.Count -gt 0) { [double]$matches[$matches.Count - 1].Groups[1].Value } else { $run.Seconds }
    $bytes = [double]$case.Bytes * $case.Rounds
    $mbs = ($bytes / 1MB) / $seconds
    $iops = $case.Rounds / $seconds
    $results += [pscustomobject]@{
        block = $case.Name
        block_bytes = $case.Bytes
        rounds = $case.Rounds
        bytes = [long]$bytes
        seconds = [math]::Round($seconds, 3)
        mib_per_s = [math]::Round($mbs, 2)
        iops = [math]::Round($iops, 1)
        per_read_ms = [math]::Round(1000 * $seconds / $case.Rounds, 2)
    }
    Write-Log ('{0}: {1:N1} MiB in {2:N3} s -> {3:N2} MiB/s, {4:N1} IOPS, {5:N2} ms/read' -f `
        $case.Name, ($bytes / 1MB), $seconds, $mbs, $iops, (1000 * $seconds / $case.Rounds))
    $lba = $offset
}

$report = [ordered]@{
    timestamp = (Get-Date -Format 'yyyyMMdd-HHmmss')
    transport = 'Firehose (9008) over USB; NOT the ShengUfs kernel driver'
    port = $Port
    start_lba = $StartLba
    sector_bytes = $sector
    cases = $results
    note = 'Per-read command latency is included; kernel-path numbers need native-ufs-bench in a rebuilt kernel (docs/UFS-AUDIT-2026-12-06.md).'
}
$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Work 'bench.json') -Encoding UTF8
$summary = @()
$summary += 'UFS Firehose read baseline'
$summary += ('port      : ' + $Port)
$summary += ('start LBA : ' + $StartLba)
$summary += ('transport : Firehose over USB (not the kernel driver)')
foreach ($r in $results) {
    $summary += ('{0,-6} x{1,-4} {2,9:N0} B  {3,7:N2} MiB/s  {4,8:N1} IOPS  {5,6:N2} ms/read' -f `
        $r.block, $r.rounds, $r.bytes, $r.mib_per_s, $r.iops, $r.per_read_ms)
}
$summary | Set-Content -LiteralPath (Join-Path $Work 'bench.txt') -Encoding UTF8
Write-Log ('report: ' + (Join-Path $Work 'bench.json'))
if (-not $KeepWork) {
    Get-ChildItem $Work -Filter 'bench-*.bin' -File -ErrorAction SilentlyContinue | Remove-Item -Force
}
