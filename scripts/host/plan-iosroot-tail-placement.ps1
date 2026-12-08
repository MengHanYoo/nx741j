#requires -Version 5.1
<#
  Plan a tail placement for the iOS root inside the userdata partition.

  Why: the current layout writes the root near the START of userdata
  (part_off 3.5–20.3 GB), which destroys the f2fs superblock/metadata area that
  Android's /data needs. Booting a stock boot_a then fails and lands in recovery.

  Moving the pinned root to the tail keeps the head of userdata intact, so:
    * Android boots and mounts /data normally (its metadata is untouched);
    * the iOS root lives in the last few GiB of userdata as a contiguous extent.

  What this script produces:
    * a new pinfile-style extents JSON (one contiguous extent) rooted at the tail;
    * the LBA window and the resulting gap in front of / behind the root.

  Coupling (important): the kernel learns the root extents from the ADT, so a new
  placement JSON requires rebuilding the payload/boot_a with
  `proven-loader/build-payload.sh` (ROOT_EXTENTS=<new json>).

  Limits:
    * a factory reset / `fastboot format userdata` still erases the tail;
    * Android's f2fs may allocate into the tail once /data fills up. Keep a margin
      (default 8 GiB) and monitor Android free space; a f2fs shrink of /data is the
      hard guarantee, see docs/LAYOUT-TAIL-PLACEMENT-2026-12-06.md.

  Examples:
    .\plan-iosroot-tail-placement.ps1 -Image E:\...\iosroot-gated3.img -OutJson E:\...\extents-tail.json
    .\plan-iosroot-tail-placement.ps1 -Image ... -OutJson ... -TailMarginMiB 16384 -DryRun
#>
param(
    [Parameter(Mandatory = $true)][string]$Image,
    [Parameter(Mandatory = $true)][string]$OutJson,
    [long]$UserdataFirstLba = 4875048,
    [long]$UserdataLastLba = 248838138,
    [int]$TailMarginMiB = 8192,
    # Persistent NXLOG region placed in the tail margin (0 = do not emit one).
    [int]$LogRegionMiB = 4,
    [string]$LogOutJson = '',
    [int]$SectorSize = 4096,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Image)) { throw "missing image: $Image" }
$imageBytes = (Get-Item -LiteralPath $Image).Length
if ($imageBytes % $SectorSize) { throw "image size $imageBytes is not a multiple of $SectorSize" }

$imageSectors = [long]($imageBytes / $SectorSize)
$marginSectors = [long]$TailMarginMiB * 1MB / $SectorSize
$userdataSectors = $UserdataLastLba - $UserdataFirstLba + 1
$startLba = $UserdataLastLba + 1 - $marginSectors - $imageSectors

if ($startLba -le ($UserdataFirstLba + 1024)) {
    throw "image does not fit: start LBA $startLba would land inside the userdata head"
}
$endLba = $startLba + $imageSectors - 1
$headGiB = ($startLba - $UserdataFirstLba) * $SectorSize / 1GB
$tailGiB = ($UserdataLastLba - $endLba) * $SectorSize / 1GB

$partOffBytes = ($startLba - $UserdataFirstLba) * $SectorSize
$logSectors = [long]$LogRegionMiB * 1MB / $SectorSize
$logStartLba = $endLba + 1
$logEndLba = $logStartLba + $logSectors - 1
if ($logSectors -gt 0 -and $logEndLba -gt $UserdataLastLba) {
    throw "log region does not fit in the tail margin ($LogRegionMiB MiB)"
}
$table = [ordered]@{
    file = 'iosroot-tail.img'
    size = $imageBytes
    extents = @(, @(0, $partOffBytes, $imageBytes, 4232))
    placement = [ordered]@{
        mode = 'tail'
        userdata_first_lba = $UserdataFirstLba
        userdata_last_lba = $UserdataLastLba
        userdata_sectors = $userdataSectors
        root_first_lba = $startLba
        root_last_lba = $endLba
        root_sectors = $imageSectors
        tail_margin_mib = $TailMarginMiB
        head_free_gib = [math]::Round($headGiB, 1)
        tail_free_gib = [math]::Round($tailGiB, 1)
    }
}

"image              {0:N0} bytes ({1:N0} sectors)" -f $imageBytes, $imageSectors
"userdata           LBA {0:N0}..{1:N0} ({2:N1} GiB)" -f $UserdataFirstLba, $UserdataLastLba, ($userdataSectors * $SectorSize / 1GB)
"root placement     LBA {0:N0}..{1:N0} (part_off {2:N0} bytes)" -f $startLba, $endLba, $partOffBytes
"head left for /data {0:N1} GiB" -f $headGiB
"tail margin         {0:N1} GiB ({1:N0} sectors)" -f $tailGiB, $marginSectors
if ($logSectors -gt 0) {
    "log region          LBA {0:N0}..{1:N0} ({2} MiB, part_off {3:N0})" -f $logStartLba, $logEndLba, $LogRegionMiB, (($logStartLba - $UserdataFirstLba) * $SectorSize)
}

if ($DryRun) {
    $table | ConvertTo-Json -Depth 6
    return
}

# No BOM: proven-loader/tools/postprocess-ios-adt.py parses this with json.loads.
$json = $table | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($OutJson, $json, (New-Object System.Text.UTF8Encoding($false)))
"wrote $OutJson"
if ($logSectors -gt 0 -and $LogOutJson) {
    $logTable = [ordered]@{
        file = 'nxlog-region.img'
        size = $logSectors * $SectorSize
        extents = @(,@([long]0, [long](($logStartLba - $UserdataFirstLba) * $SectorSize), [long]($logSectors * $SectorSize), [long]4232))
        placement = [ordered]@{
            mode = 'tail-log'
            region_first_lba = $logStartLba
            region_last_lba = $logEndLba
            region_sectors = $logSectors
        }
    }
    [System.IO.File]::WriteAllText($LogOutJson, ($logTable | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    "wrote $LogOutJson"
}
