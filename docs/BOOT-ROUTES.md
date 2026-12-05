# NX741J boot routes

Updated: 2026-12-05

The phone has two independent entry mechanisms. They must be diagnosed and
tested separately.

> Consolidated status view (2026-12-04): [ROUTES-CONSOLIDATED-2026-12-04.md](ROUTES-CONSOLIDATED-2026-12-04.md).
> Route B is not only blocked: it reached `published=2` on 2026-11-22; the current Mu BDS failure is a regression.
> **Route B is paused by the owner: do not spend time on Mu handle enumeration now.**
> 2026-12-05: Route A was rebuilt from the original 20H392 IPSW and passed the
> static/QEMU gates. The new candidate is not yet device-tested; see
> [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md).
> Also on 2026-12-05, a November postboot snapshot was rejected because its
> `/sbin/launchd` was zero-filled. The recovery now uses the original-IPSW
> root `ec2afaeb…` and gates process 1 before writing; see "Recovering from
> `calling setconf`" below.

| Route | Entry | Current use | State |
|---|---|---|---|
| A | `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0` | Proven iOS development route | Userspace proven; visible post-GPU frame open |
| B | `efisp P7 -> rawdump payload + Mu FD -> BDS -> UniXNUDxe -> DarwinBoot` | Firmware diagnostics | Blocked in Mu |

Do not leave a custom P7 efisp installed when testing `boot_a`, and do not
change `boot_a` while testing the Mu route.

Both routes also have tracked board/config/patch-series profiles:

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-a
scripts/switch-route.sh route-b
```

Route A is the repository default. Route B is paused by the owner.

## Route A: ABL to boot_a

### Boot graph

```text
XBL / ABL
  -> Android boot v4 header
  -> NX741J arm64 Image loader
  -> embedded SWEETXNU payload
  -> XNU 8796.141.3
  -> fixed 39-extent HFSX
  -> ufsroot0
  -> launchd / SpringBoard
```

The Image is kernel-only. It has no Android ramdisk and does not contain a Mu
firmware volume. The payload includes the kernel, ADT, trust caches, boot
arguments, pinned root extents, and optional `pandora-fw-extents`.

### Source layout

| Path | Purpose |
|---|---|
| `proven-loader/start.S` | arm64 entry and exception state |
| `proven-loader/loader.c` | relocatable loader, argument handoff and console |
| `proven-loader/payload.S` | embeds SWEETXNU in the arm64 Image |
| `proven-loader/tools/mkadt_nx741j.py` | builds the NX741J ADT |
| `proven-loader/tools/mkpayload.py` | builds SWEETXNU |
| `proven-loader/tools/mkbootimg_v4.py` | creates Android boot v4 |
| `scripts/build-proven-route.sh` | complete root, payload and boot-image build |
| `scripts/check-proven-route.py` | static boot/root/extent gate |
| `scripts/run-proven-loader-qemu.sh` | loader/XNU QEMU entry check |
| `scripts/host/fastboot-boot-proven.ps1` | pinned RAM-only start |

### Build

Run in the root WSL environment:

```sh
cd /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j
sudo ./scripts/build-proven-route.sh
```

The default inputs are declared at the top of the script:

| Input | Default or environment variable |
|---|---|
| Original-IPSW HFSX root | `BASE_ROOT` |
| Patched root | `ROOT` |
| Local writable working root | `ROOT_STAGE`, defaults to `/var/tmp/<ROOT basename>` |
| Fixed extent table | `EXTENTS` |
| Prelinked XNU | `KERNEL` |
| iPhone X product tree | `D22AP_ADT` |
| Trust caches | built from the pinned IPSW and Metal plugin |
| Userdata bounds | `USERDATA_FIRST=4875048`, `USERDATA_LAST=248838138` |

If `BASE_ROOT` is absent, the script invokes
`scripts/build-iosroot-nx741j.sh` and reconstructs it from the original
20H392 IPSW. A stale or missing `iosroot-GOLDEN.img` is not substituted.

The script:

1. copies the original-IPSW root to local `ROOT_STAGE` if it does not exist;
2. applies the MobileGestalt, launchd/SpringBoard and GPU repair;
3. resolves `iosfw.img` through the pinned extent table;
4. builds the SWEETXNU payload and `loader-boot.img`;
5. runs the static gate;
6. emits the exact root write delta.
7. publishes to E-drive `ROOT` only after every check passes, and refuses to
   overwrite a different published hash.

On WSL, use `mount -o loop,force`. The explicit `loop,rw` combination can be
downgraded to read-only by the mount helper; the script checks the effective
mount options and fails closed before modification.

Typical output:

```text
out/proven-route/loader-boot.img
out/proven-route/payload.img
out/proven-route/boot-check.json
out/proven-route/root-delta.json
out/proven-route/root-delta/
```

### Static gate

`build-proven-route.sh` invokes the gate automatically. To run it against an
existing image:

```sh
python3 scripts/check-proven-route.py \
  --boot out/proven-route/loader-boot.img \
  --root /path/to/iosroot-NX741J-20H392-proven-20261122.img \
  --extents /path/to/nx741j-iosroot-extents-20261122.json \
  --fw-extents out/proven-route/iosfw-extents.json \
  --adt-tools proven-loader/tools \
  --json-out out/proven-route/boot-check.json
```

The gate rejects:

- a non-v4 boot header;
- a non-Image kernel;
- a nonzero Android ramdisk;
- a missing `SWEETXNU`;
- a segment with wrong bounds;
- stale physical root/firmware mappings;
- missing trust caches;
- wrong boot arguments;
- a root or extract mismatch.

### QEMU entry gate

```sh
sudo ./scripts/run-proven-loader-qemu.sh 90
```

The expected result is that the loader and XNU execute. QEMU then stops in
`find_gicr_pe_base` because its `virt` machine does not model the NX741J
`GICR@0x17080000`. This is a model boundary, not a hardware pass.
Use `EVIDENCE` and `WORK` to preserve an older run in a separate directory:

```sh
sudo env BOOT_OUT=/path/to/build \
  EVIDENCE=/path/to/new-qemu-evidence \
  WORK=/var/tmp/new-qemu-work \
  ./scripts/run-proven-loader-qemu.sh 90
```

### RAM-only start

The supported data-a-live-compatible development operation is:

```text
fastboot boot <boot-image>
```

It loads the image into RAM. It does not write a partition.

Use the pinned proven image:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1
```

For a newly built image, compute its hash and pass it explicitly:

```powershell
$image = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\loader-boot.img'
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $image).Hash.ToLowerInvariant()
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1 `
  -Image $image -ExpectedSha256 $hash
```

The script:

1. checks the image hash;
2. waits for exactly one fastboot device;
3. verifies the product string contains `NX741J`;
4. invokes only `fastboot boot`;
5. records `partition_write = false`.

If no fastboot device is present, it fails without changing the phone. A
timeout is not permission to flash the boot partition.

### Historical installed boot_a evidence

The route was also installed through 9008 in a fully verified session:

- root delta: 13 blocks in 9 ranges;
- GPU repair delta: 5,594 blocks in 41 ranges;
- stock efisp was restored;
- `boot_a` was written and read back;
- boot SHA-256:
  `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398`;
- report:
  `out/proven-route/device-write-20261123-002700/write-report.json`.

`scripts/host/write-proven-route-9008.ps1` is a recovery/install tool, not the
normal development launcher. It must only be used with a fresh live-GPT audit
and explicit intent to write the device. The normal route remains
`fastboot boot`.

### Recovering from `calling setconf`

If the kernel stops at:

```text
bsd_init:vfs_mountroot->bsd_init:calling setconf
```

first perform a read-only check of the first pinned root extent. This failure
has been confirmed as Android using `userdata` between iOS boots and zeroing
the pinned HFSX. Rebuilding the image or flashing `boot_a` again does not fix
mounting.

The 2026-12-05 recovery uses:

- root image:
  `iosroot-artifacts/iosroot-NX741J-20H392-proven-20261205.img`,
  17,179,869,184 bytes;
- image SHA-256:
  `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4`;
- 39 extents inside `userdata` LBA 4,875,048..248,838,138;
- `/sbin/launchd` SHA-256 must be
  `12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c`;
- the older `postboot-hfs-staged.img` (`dc0a1d9f…`) is self-consistent as a
  whole but its `/sbin/launchd` is zero-filled. It makes process 1 fail with
  `ENOEXEC` and must not be used.
- On 2026-12-05 the correct root was written through all 39 extents with a
  per-extent readback match, HFSX `HX`, and reset; report:
  `out/proven-route/root-extent-write-20261205-121828/report.json`.
  The phone cleared the old process-1 panic and shows the Apple logo. USB
  remains unenumerated because step 7 is frozen.

With the phone in 9008 and the Firehose session already loaded, run the
single-block preflight:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\write-iosroot-extents-9008.ps1 `
  -Image E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-proven-20261205.img `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json `
  -PreflightOnly -SkipSahara -SkipConfigure
```

After the preflight matches, perform the full recovery:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\write-iosroot-extents-9008.ps1 `
  -Image E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-proven-20261205.img `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json `
  -SkipSahara -SkipConfigure
```

The tool writes only blocks covered by the fixed extents. It does not modify
the GPT, `boot_a`, `efisp`, or any block outside those extents. Before writing,
`scripts/verify-proven-root.sh` checks `/sbin/launchd`. After reset, look for
`BSD root: ufsroot0`, `hfs: mounted iOSRoot`, and the absence of a process-1
`ENOEXEC`.

### Runtime evidence

The live pinned HFSX showed:

```text
Successfully spawned SpringBoard[26] because system support
Successfully spawned backboardd[56] because speculative
Successfully spawned lsd[...] because ipc (mach)
com.apple.datamigrator exited due to exit(0)
```

HFSX allocation advanced from 184,164 to 185,376 files. This proves mount and
userspace. A visible lockscreen after the GPU repair is still the open item.

## Route B: efisp to Mu UEFI

### Boot graph

```text
ABL
  -> efisp P7 PE loader
  -> rawdump + 0: 64 MiB UniXNU payload
  -> rawdump + 64 MiB: 4 MiB SILICIUM_UEFI.fd
  -> copy FV to 0xFF300000
  -> mask IRQ, disable MMU/caches, branch to Mu
  -> BDS
  -> UniXNUDxe
  -> UniXNU.efi
  -> DarwinBoot
  -> XNU
```

This route does not use `boot_a`.

### Source and artifacts

| Path | Purpose |
|---|---|
| `loader/p7.c` | current efisp loader |
| `loader/build-p7.sh` | builds the PE32+ loader |
| `loader/images/efisp-p7.img` | 3 MiB efisp image |
| `scripts/host/flash-rawdump-9008.ps1` | writes payload and 4 MiB FD |
| `scripts/host/flash-boota-9008.ps1` | generic Firehose write/read helper |
| `package/firmware-overlay/` | board-level Mu/UEFI changes |
| `docs/EFISP-ROUTE-ANALYSIS.md` | layout, trust boundary and rollback |

### Build

Build the UEFI firmware with the normal firmware gate:

```sh
sudo ./scripts/build-and-test.sh /path/to/UniXNU
```

Build or inspect the P7 loader:

```sh
cd loader
./build-p7.sh
sha256sum images/efisp-p7.img
```

Required images:

| Image | Size | Layout |
|---|---:|---|
| UniXNU payload | exactly 64 MiB | rawdump + 0 |
| `SILICIUM_UEFI.fd` | exactly 4 MiB | rawdump + 64 MiB |
| `efisp-p7.img` | 3 MiB | efisp partition |

### Write order

This is a diagnostic 9008 route. Keep the device in one Firehose session and
verify each region:

1. write payload at LUN0 sector `4743976`;
2. write FD at LUN0 sector `4760360`;
3. write `efisp-p7.img` at LUN4 sector `748894`;
4. read back all three regions;
5. reset only after all hashes match.

The repository helper for the first two regions is:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts\host\flash-rawdump-9008.ps1 `
  -Payload <64-MiB-payload.img> -Fd <4-MiB-SILICIUM_UEFI.fd> -NoReboot
```

The efisp helper is:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts\host\flash-boota-9008.ps1 `
  -Img loader\images\efisp-p7.img `
  -StartSector 748894 -Label efisp -Lun 4 -PartitionBytes 3145728 `
  -SkipSahara -SkipConfigure -NoReboot
```

The helper names are historical; `flash-boota-9008.ps1` is a generic Firehose
writer and the second command explicitly targets `efisp`, never `boot_a`.

### Current blocker

The current route reaches Mu and stops before DarwinBoot:

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

Mu's `LocateHandleBuffer(AllHandles, ...)` returns zero. New firmware modules
or repeated random images are not a valid substitute for fixing Mu handle and
protocol initialization.

### Rollback

The stock efisp is required:

```text
SHA-256 4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17
size    3145728 bytes
```

Write it to the same efisp location, read it back, and reset. Keep a verified
copy outside the build output directory.

## Recovery boundaries

1. RAM-only route failure: power cycle; no partition was written.
2. Installed `boot_a` route failure: use the Android stock boot image and 9008.
3. efisp route failure: restore stock efisp; do not modify `boot_a` in the same
   diagnosis.
4. A QEMU GICR failure does not authorize a device write.
5. Any GPT or base-extent mismatch must stop the write before Firehose.

See [TASKS-AND-ISSUES.md](TASKS-AND-ISSUES.md) for current status and
[PROVEN-ROUTE-2026-11-23.md](PROVEN-ROUTE-2026-11-23.md) for complete device
evidence.
