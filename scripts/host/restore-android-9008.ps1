#requires -Version 5.1
<#
  Restore Android on the NX741J after a payload/`boot_a` experiment, in one shot.

  This codifies the 2026-12-07 incident lesson (docs/INCIDENT-2026-12-07-android-fastboot-loop.md):
  flashing a payload into `boot_a` leaves three things out of sync and the phone drops to
  restricted fastboot on every boot -

    1. `boot_a` no longer matches `vbmeta_a` (AVB)
    2. `misc` may hold "bootonce-bootloader"
    3. `slot-unbootable:a` may be "yes"

  The script writes the stock `boot_a`, the vbmeta that belongs to it, clears the misc
  command field, and only then resets. Every write is read back and hash-checked.

  It runs over 9008 only (the phone's fastboot is a restricted build that rejects
  `flash`/`erase`/`oem` with "unknown command"), so put the phone in EDL first.

  Example:
    powershell -File restore-android-9008.ps1 -DryRun
    powershell -File restore-android-9008.ps1
#>
param(
    [string]$BootImg = '',
    [string]$VbmetaImg = '',
    [int]$WindowSec = 900,
    [switch]$SkipVbmeta,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$writer = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\flash-boota-9008.ps1'
$reader = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\read-9008.ps1'
$work = 'E:\default-workspace\z80u-collect\_tmp\android-restore'
$zero = Join-Path $work 'zero4k.bin'

function Log([string]$m) { Write-Output ('[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $m) }
function Fail([string]$m) { Log ('FAILED: ' + $m); exit 1 }
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
function Find-Edl {
    $p = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -match '9008' } | Select-Object -First 1
    if ($p) { return $p.FriendlyName }
    return $null
}

foreach ($f in @($BootImg, $VbmetaImg)) {
    if ($f -and -not (Test-Path -LiteralPath $f)) { Fail "missing source image: $f" }
}
if (-not $BootImg -or (-not $VbmetaImg -and -not $SkipVbmeta)) {
    # Auto-discover a *consistent pair*: boot.img and vbmeta.img from the same
    # package directory. Mixing them (for example the HyperOS boot with the
    # 2026-11-09 partition-backup vbmeta) is exactly what strands ABL in fastboot.
    $candidates = @(
        'E:\Nubia_Flash_Brick\NX741J_HyperOS_12.3\Firmware'
    )
    $candidates += Get-ChildItem 'E:\Nubia_Flash_Brick' -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName 'Firmware' } |
        Where-Object { $candidates -notcontains $_ }
    $candidates += Get-ChildItem 'E:\Nubia_Flash_Brick' -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName 'images' } |
        Where-Object { $candidates -notcontains $_ }
    $found = $null
    foreach ($dir in $candidates) {
        $b = Join-Path $dir 'boot.img'
        $v = Join-Path $dir 'vbmeta.img'
        if ((Test-Path $b) -and ((Test-Path $v) -or $SkipVbmeta)) {
            if ((Get-Item $b).Length -eq 100663296 -and ((-not (Test-Path $v)) -or (Get-Item $v).Length -eq 65536)) {
                $found = @{ Boot = $b; Vbmeta = $v; Dir = $dir }
                break
            }
        }
    }
    if (-not $found) { Fail 'no consistent boot.img + vbmeta.img pair found under E:\Nubia_Flash_Brick' }
    if (-not $BootImg) { $BootImg = $found.Boot }
    if (-not $VbmetaImg -and -not $SkipVbmeta) { $VbmetaImg = $found.Vbmeta }
    Log ("auto-discovered pair from {0}" -f $found.Dir)
}
$bootBytes = (Get-Item -LiteralPath $BootImg).Length
$vbmetaBytes = (Get-Item -LiteralPath $VbmetaImg).Length
if ($bootBytes -ne 100663296) { Fail ("boot_a must be 100663296 B (the partition size), got $bootBytes") }
if ($vbmetaBytes -ne 65536) { Fail ("vbmeta_a must be 65536 B, got $vbmetaBytes") }

Log ("boot_a   {0} B sha256 {1}" -f $bootBytes, (Sha $BootImg).Substring(0, 16))
Log ("vbmeta_a {0} B sha256 {1}" -f $vbmetaBytes, (Sha $VbmetaImg).Substring(0, 16))
Log 'plan: boot_a LUN4 119078x24576 -> vbmeta_a LUN4 143706x16 -> misc LUN0 8200x1 (zeroed) -> reset'
if ($SkipVbmeta) { Log 'plan: vbmeta_a will NOT be rewritten (-SkipVbmeta)' }

if ($DryRun) {
    Log 'dry run: sources are valid, nothing written'
    exit 0
}

Log "waiting up to $WindowSec s for 9008"
$deadline = (Get-Date).AddSeconds($WindowSec)
$seen = $null
while ((Get-Date) -lt $deadline) {
    $seen = Find-Edl
    if ($seen) { break }
    Start-Sleep -Seconds 3
}
if (-not $seen) { Fail 'no 9008 port appeared' }
Log "9008 up: $seen"

# 1. boot_a
Log 'writing boot_a'
& $writer -Img $BootImg -StartSector 119078 -Label boot_a -Lun 4 -PartitionBytes 100663296 -NoReboot -SkipSahara -SkipConfigure
if (-not $?) { Fail 'boot_a write failed' }

# 2. vbmeta_a (must match boot_a, otherwise ABL refuses to boot and lands in fastboot)
if (-not $SkipVbmeta) {
    Log 'writing vbmeta_a'
    & $writer -Img $VbmetaImg -StartSector 143706 -Label vbmeta_a -Lun 4 -PartitionBytes 65536 -NoReboot -SkipSahara -SkipConfigure
    if (-not $?) { Fail 'vbmeta_a write failed' }
}

# 3. clear the misc bootloader_message command field
if (-not (Test-Path $zero)) { [IO.File]::WriteAllBytes($zero, (New-Object byte[] 4096)) }
Log 'clearing misc command field'
& $writer -Img $zero -StartSector 8200 -Label misc -Lun 0 -PartitionBytes 1048576 -NoReboot -SkipSahara -SkipConfigure
if (-not $?) { Fail 'misc clear failed' }

# 4. verify misc really is zero on the first sector
$after = Join-Path $work 'misc-restored-check.bin'
Remove-Item $after -ErrorAction SilentlyContinue
& $reader -StartSector 8200 -Sectors 1 -Lun 0 -OutFile $after -Label misc -SkipSahara -SkipConfigure
if (-not (Test-Path $after)) { Fail 'misc readback missing' }
$nonzero = 0
foreach ($b in [IO.File]::ReadAllBytes($after)) { if ($b -ne 0) { $nonzero++ } }
if ($nonzero -ne 0) { Fail "misc still has $nonzero non-zero bytes" }
Log 'misc verified clear'

# 5. reset
$power = Join-Path $work 'power.xml'
'<?xml version="1.0" ?><data><power value="reset"/></data>' | Set-Content -Path $power -Encoding ASCII
$com = (Find-Edl) -replace '.*\((COM\d+)\).*', '$1'
if (-not $com) { $com = 'COM4' }
& 'E:\default-workspace\_tmp\edl-tools\qcedlcmdhelper.exe' -p $com -m xml -f $power 2>&1 | Out-Null
Log 'reset sent'
Log 'DONE - the phone should boot Android; if it lands in TWRP instead, metadata and userdata need a paired rebuild'
