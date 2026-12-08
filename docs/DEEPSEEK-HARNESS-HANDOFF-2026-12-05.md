# DeepSeek Harness handoff: NX741J (2026-12-05)

This is a self-contained continuation snapshot for the NX741J iOS port. It
consolidates the active path, completed work, remaining work, uncertain items,
failure boundaries, script entry points, evidence hashes, and recovery commands.
It is not a request to restart from UFS bring-up or to guess new boot images.

## Read order

1. This document.
2. [TASKS-AND-ISSUES.md](TASKS-AND-ISSUES.md), the authoritative task ledger.
3. [APP-MIGRATION-2026-12-05.md](APP-MIGRATION-2026-12-05.md), including all
   four staged-app migration revisions.
4. [BOOT-ROUTES.md](BOOT-ROUTES.md), the exact Route A and Route B procedures.
5. [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md), the
   local WSL/build/QEMU state.
6. [DEVICE-TRANSFER-PERFORMANCE.md](DEVICE-TRANSFER-PERFORMANCE.md), transfer
   modes and mandatory integrity gates.
7. [DEEPSEEK-HARNESS-2026-12-05.index.json](DEEPSEEK-HARNESS-2026-12-05.index.json),
   the machine-readable task and artifact snapshot.
8. [ARCHIVE-INDEX-2026-12-05.md](ARCHIVE-INDEX-2026-12-05.md), every document
   and script with size and SHA-256.

## Current state

- The proven route is
  `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0`.
- The device has entered a visible iOS state. Live HFSX logs show `launchd`,
  `SpringBoard`, `backboardd`, `lsd`, and DataMigration.
- The initial Home Screen exposed only Photos, App Store, Phone, Messages,
  Safari, and Settings because the 32 bundles under
  `private/var/staged_system_apps` had not been installed by first-boot system
  app migration.
- The fourth migration-gated root image was written through the fixed 39
  `userdata` extents. Its report records 39 extents, `status=verified`, HFSX
  signature `HX`, and a reset request. The 39 program and 39 verify error
  streams (78 in total), plus the configure, signature, reset, and Sahara
  streams (82 `.err.txt` files overall), are all empty.
- **The write does not prove that the apps migrated.** The consumed sentinel,
  installed bundle containers, data containers, MobileInstallation log,
  LaunchServices rebuild, SpringBoard IconState, and app launch behavior still
  require readback. NX-021 remains pending first-boot verification.
- The last definite event was a reset after that write. The phone's current
  runtime state is unknown. Do not infer failure from an old Home Screen and do
  not claim success without a new readback.
- Route B remains blocked before DarwinBoot and is paused by the owner. Step 7
  remains frozen. The real-ADT QEMU smoke is deferred.

Engineering coverage for the non-frozen stages is approximately **92%**. The 92%
is a weighted estimate over the remaining work; it is **not** the unweighted mean
of the stage table (about 97.9%), and the two figures must not be derived from
each other. That is evidence/engineering coverage, not a claim that every driver
is production ready.

## Task matrix

### Complete

- NX-001 through NX-011: Android/efisp restoration, original-IPSW root and
  extents, proven loader, RAM-only boot, static/QEMU entry gates, real HFSX
  mount, launchd/SpringBoard, GPU userspace, and a visible iOS state.
- NX-017: failed boot, payload, QEMU, and flash-work cleanup.
- NX-018: tracked Route A/B board, config, and XNU-series profiles.
- NX-020: the `vfs_mountroot -> calling setconf` hang and zero-filled launchd
  failure.
- NX-023: this handoff, JSON snapshot, and generated file inventory.

### Remaining

| ID | Status | Remaining action |
|---|---|---|
| NX-021 | Device written; first-boot verification pending | Read back and audit the sentinel, 32+ app installs, data containers, MobileInstallation log, csstore, IconState, and launch behavior |
| NX-022 | Code complete; real-device benchmark pending | Run the complete 39-extent `TargetSha` test on 9008; benchmark ADB after Android is restored |
| NX-019 | Rebuild complete; device run pending | The 2026-12-05 rebuilt boot `797e894d…` passed only the static and QEMU gates; boot it on the device with RAM-only `fastboot boot` and keep the report. The device-proven image is still the 2026-11-23 `1417864756…` |
| NX-016 | Open/deferred | Thermal, sustained GPU, camera, and battery policy require real-device evidence |

### Blocked or frozen

| ID | Status | Boundary |
|---|---|---|
| NX-012 | Blocked; owner paused | Route B Mu handle/protocol initialization and `msbootpolicy.efi` |
| NX-013 | Deferred | QEMU `virt` lacks the real ADT `GICR@0x17080000`; do not repair now |
| NX-014 | Frozen | USB, Wi-Fi, audio, baseband, camera, and back display |
| NX-015 | Frozen | Persistent Data and broader performance policy |

## Boot routes

### Route A: active and proven

```text
ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0
```

The data-a-live-compatible development operation is RAM-only:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1
```

The script executes `fastboot boot`; it has no partition-write path. The current
app-migration problem is in `private/var`, so do not modify `boot_a`, efisp, or
GPT. The only supported root write surface is the fixed 39 `userdata` extents.

### Route B: diagnostic branch

```text
efisp P7 -> rawdump -> Mu UEFI -> BDS -> UniXNUDxe -> DarwinBoot
```

Current failure:

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

Fix Mu handle/protocol initialization and remove the custom P7 efisp before
resuming. Do not mix Route B work with `boot_a` diagnostics.

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-a
scripts/switch-route.sh route-b
```

## NX-021 evidence

Candidate:

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img
17,179,869,184 bytes
SHA-256 b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61
```

Pinned extents:

```text
E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json
1,695 bytes
SHA-256 2610b3d7a9ebbc1e6ff5adfe09445fa89db67918560e47654c7b4e127daf9544
```

Fourth write report:

```text
E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\root-extent-write-20261205-142422\report.json
17,235 bytes
SHA-256 BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561
status=verified
extent_count=39
hfs_signature=HX
reset=true
```

The report directory holds 39 `extent-NN-program.err.txt` and 39
`extent-NN-verify.err.txt` files (78), plus configure, HFS signature, reset, and
Sahara streams: 82 `.err.txt` files overall, all zero bytes.

The migration gate is:

```text
MIIsBuildUpgrade == true
  -> System App Migration is complete

MIIsBuildUpgrade == false
  -> check DMIsMigrationNeeded
     true  -> migration required
     false -> record build and mark complete
```

Removing `RoleUserMigration.plist` alone is insufficient. Removing
`LastBuildInfo.plist` and `MigrationInfo.plist` incorrectly selects the
erase-install branch. The fourth revision keeps matching 20H392 build state,
keeps the DataMigration sentinel, and removes rebuildable LaunchServices, lsd,
IconState, and stale migration state.

Proved:

- Image hash matched.
- 39/39 fixed extents were programmed.
- Report status is verified and the HFSX signature is `HX`.
- Every program/verify error stream (39 program and 39 verify) is empty.
- Reset was requested.

Not proved:

- The datamigrator sentinel was consumed.
- `Bundle/Application` contains at least 32 app install results.
- App data containers were created.
- MobileInstallation logged SystemAppMigrator installations.
- `lsd` rebuilt LaunchServices.
- SpringBoard generated a new `IconState.plist`.
- Expected icons are visible and launch.

## First-boot audit

With an existing LaunchServices database, historical boot time was about 2-5
minutes. A from-scratch rebuild took about 15-19 minutes. Allow **20-35
minutes** for migration plus containers and database rebuild. Do not declare
failure before **40 minutes**.

With the phone in 9008, perform a read-only extent readback:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\read-iosroot-extents-9008.ps1 `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json
```

Audit the resulting image:

```powershell
wsl.exe -u root bash /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/audit-firstboot-migration.sh `
  /mnt/e/default-workspace/z80u-collect/READBACK_IMAGE.img
```

Required observations:

```text
private/var/datamigrator/migrate                  consumed or removed
private/var/containers/Bundle/Application         at least 32 install results
private/var/mobile/Containers/Data/Application    new or migrated containers
mobile_installation.log                           SystemAppMigrator install records
RoleUserMigration.plist                           regenerated
LaunchServices csstore                            rebuilt by lsd
IconState.plist                                   regenerated by SpringBoard
```

All 32 staged main executables matched the actual payload trust cache. If a
future log says `NOT in the trust cache`, fix the trust chain instead of
enabling `SystemAppMigratorIgnoreAppsNotInTrustCache` as a silent bypass.

## WSL, build, and QEMU

| Item | Current value |
|---|---|
| CPU | AMD Ryzen 9 5950X, 16C/32T |
| Windows RAM | about 31.9 GiB |
| WSL | Ubuntu 2 |
| WSL vCPU / RAM / swap | 16 / 20 GB / 8 GB |
| Kernel tree | `/opt/work/nx741j-build/UniXNU` |
| UEFI tree | `/opt/work/uefi-sheng-main` |
| Toolchain | `/opt/unixnu-linux` |
| QEMU fixture | 16 GB RAM, 8C/16T |
| Default kernel jobs | 16 |

Environment gate:

```powershell
wsl.exe -d Ubuntu -u root -- bash `
  /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/check-wsl-env.sh
```

The exact build and loader-QEMU commands are in
[WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md). Build from
the original 20H392 IPSW, never from `iosroot-GOLDEN.img`. The loader QEMU test
does not model NX741J UFS, GIC, display, touch, or PMGR. Its expected stop is:

```text
SWEET GIC: virtual timer INTID 27
panic: find_gicr_pe_base: cannot find GICR base for core 0 @pe_fiq.c:89
```

That is a model boundary, not a new real-device regression. NX-013 is deferred.

## 9008 and ADB transfer

For 9008, `UsbReadback` remains the safe default. `TargetSha` is implemented and
offline-tested but must pass all 39 extents on the real device before becoming a
default. It passes only when the tool exit code is zero, the target-side digest
marker appears, a 64-digit SHA-256 is parsed, and it equals the host range hash.

The Android write path is staged `adb push` followed by 8-thread
`pinfile rawimport` and a mandatory whole-image `rawhash`. The read path streams
`pinfile rawread`, hashes the full file on the host, and renames `.part` only
after success. Historical same-device measurements were about 303 MB/s for
push, 1,440 MB/s for 8-thread import, and 65.4 seconds for the 16 GiB path; the
old exec-in pipe was about 55 MB/s. These are historical values, not new
measurements.

See [DEVICE-TRANSFER-PERFORMANCE.md](DEVICE-TRANSFER-PERFORMANCE.md) for exact
parameters and script commands.

## Artifact hashes

| Artifact | SHA-256 |
|---|---|
| Original 20H392 IPSW | `ece1194f7e233e9109c5790a8d23a4564a10a254e15ec5b09978a343265568fb` |
| Base root rebuilt from the original IPSW | `b2eaefb9f80937bdabdaa9ac3374817de3a47a2a2d4142137d6e9024a9a70307` |
| Proven patched root | `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4` |
| Device-proven boot_a | `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398` |
| Metal plugin | `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` |
| Stock efisp | `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` |
| Android restore boot_a | `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` |
| Migration-gated root | `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61` |
| Fourth write report | `BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561` |

Large images, IPSWs, full write reports, and build products remain on the E:
drive outside Git.

## Open questions

1. Did the fourth image complete first-boot migration and LaunchServices
   rebuild on the device?
2. If icons remain missing, which stage failed: sentinel consumption,
   SystemAppMigrator installation, csstore creation, or SpringBoard layout?
3. Is `TargetSha` stable for all 39 extents on the real phone?
4. What are the new ADB read/write rates after Android is restored?
5. Does the current 9008 entry still contain the fourth revision's
   `private/var` result? Read it back before assuming either outcome.
6. An older DeepSeek run reached
   `NATIVE_UFS: publication done=1 published=2`. The current project has moved
   beyond that to visible iOS and HFSX userspace; do not regress the task to UFS
   bring-up.
7. The 2026-12-05 rebuilt boot `797e894d…` passed only the static and QEMU
   gates and has not been booted on the device; the device-proven image is still
   the 2026-11-23 `1417864756…`, so NX-019 is "rebuild complete, device run
   pending".

## Workspace and Git

- Repository:
  `E:\default-workspace\z80u-collect\repos\UniXNU-nx741j`
- Branch: `main`
- Snapshot HEAD: `f2a282e`
- GitHub target: `MengHanYoo/nx741j`, branch `unixnu-nx741j`
- No commit was made in this archive turn. The repository `AGENTS.md` requires
  an explicit user request before committing.
- Existing uncommitted migration, performance, and audit work must be preserved.
  Run `git status --short`; never run `git reset --hard` or `git clean`.

## Direct resume prompt

```text
Read docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md,
docs/TASKS-AND-ISSUES.md, docs/APP-MIGRATION-2026-12-05.md, and
docs/DEEPSEEK-HARNESS-2026-12-05.index.json first.

Continue Route A and NX-021 first-boot migration verification. Do not restart
UFS bring-up or modify boot_a, efisp, GPT, or Route B. With the phone in 9008,
perform a read-only 39-extent readback and run audit-firstboot-migration.sh.
Allow 20-35 minutes for first boot and do not declare failure before 40 minutes.
Check sentinel consumption, Bundle/Application, data containers,
mobile_installation.log, LaunchServices, IconState, and app launch behavior.

Do not flash or erase boot, do not mix Route B, do not enable
SystemAppMigratorIgnoreAppsNotInTrustCache, do not repair the deferred QEMU
smoke, and do not commit automatically. Report the evidence file and conclusion
before choosing the next action.
```
