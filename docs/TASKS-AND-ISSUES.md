# NX741J task, issue, and evidence ledger

Updated: 2026-12-05 (Asia/Shanghai)

This is the authoritative inventory for the repository. Historical handoff and
probe documents remain available, but their unresolved items are consolidated
and classified here.

The local workspace, uncommitted work, and DeepSeek Harness resume procedure
are recorded in [HANDOFF-2026-12-03.md](HANDOFF-2026-12-03.md).
The 2026-12-05 WSL2, original-IPSW rebuild, and QEMU evidence are recorded in
[WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md).
The follow-up staged-app and Home Screen repair is recorded in
[APP-MIGRATION-2026-12-05.md](APP-MIGRATION-2026-12-05.md).

Status terms:

- **DONE**: source, artifact, and verification evidence exist.
- **OPEN**: actionable work remains, but no hardware or authority blocks it.
- **BLOCKED**: a reproducible external or architectural blocker is recorded.
- **FROZEN**: explicitly deferred by the owner.
- **SUPERSEDED**: retained as history; it is not on the active path.

## Executive status

- The last verified Android state was healthy: `sys.boot_completed=1`,
  slot `_a`, Android 17 `CP2A.260605.016`.
- The iOS `ABL -> boot_a` userspace path is proven. Live HFSX logs show
  `launchd`, `SpringBoard`, `backboardd`, `lsd`, and DataMigration running.
- WSL2 is operational with 16 vCPUs, about 20 GiB RAM, and the complete
  build/QEMU toolchain. A fresh Route A candidate was rebuilt from the original
  IPSW and passed the static and QEMU gates on 2026-12-05.
- The previous Apple-logo-only state was traced to a missing
  `NativeAdrenoMetal` plugin, missing `iosfw.img`, and omitted GPU arguments.
  The exact prior plugin and firmware mapping were restored in a verified
  9008 write.
- The user subsequently confirmed that the device entered iOS. The proven
  route is therefore visibly established; the remaining app-completeness issue
  is tracked as NX-021.
- The `efisp -> rawdump -> Mu UEFI -> DarwinBoot` route is a separate diagnostic
  path. It remains blocked in Mu and is not the installed iOS route.
- Step 7 is frozen. Persistent Data and performance work remain frozen until
  a visible iOS system state is available.

## Progress

| Official stage | Coverage | Verified boundary |
|---|---:|---|
| 1. Inputs and build tree | 100% | Original iPhone X 20H392 IPSW; local sources and toolchain pinned |
| 2. Shared support and OS ABI | 100% | iOS 16.7.16/20H392 profile |
| 3. Device repository and firmware data | 100% | NX741J board, ADT, GPT, extents, firmware assets |
| 4. Build, payload, and boot image | 100% | Repository-local `proven-loader` builds successfully |
| 5. Kernel and hardware description | 100% | Loader -> SWEETXNU -> XNU -> HFSX proven on device |
| 6. Drivers | about 90% | Storage/display/HID/CPU integrated; visible GPU result and final thermal/performance policy open |
| 7. USB/Wi-Fi/audio/baseband/camera/back display | frozen | Excluded from the current percentage |
| 8. Records, startup, recovery | about 95% | Source, hashes, reports and cleanup consolidated; visible iOS confirmed, capture optional |

Approximate coverage for the active stages is **92%**, excluding the explicitly
frozen stage 7. The 92% is a weighted estimate over the remaining work (kernel,
drivers and the root volume carry the bulk; NX-021 first-boot acceptance and
NX-016 thermal/performance closeout make up the remainder). It is **not** the
unweighted mean of the stage table, which computes to about 97.9%; the two
figures use different definitions and must not be derived from each other. The
percentage is engineering coverage, not a claim that all hardware works.

## Active work items

| ID | Item | Status | Evidence | Remaining action |
|---|---|---|---|---|
| NX-001 | Restore Android after iOS experiments | DONE | `out/proven-route/device-write-20261123-004523/write-report.json`; boot SHA-256 `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` | None |
| NX-002 | Restore stock efisp | DONE | SHA-256 `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` | None |
| NX-003 | Build original-IPSW HFSX root and fixed extents | DONE | 39 extents, 4,194,304 blocks, DMA below 36 bits | None |
| NX-004 | Integrate proven loader source into this repository | DONE | `proven-loader/`, `scripts/build-proven-route.sh` | Keep it buildable after cleanup |
| NX-005 | RAM-only `fastboot boot` path | DONE | `scripts/host/fastboot-boot-proven.ps1`; no flash/erase command | Device must enumerate as fastboot |
| NX-006 | Static boot/root/extent gate | DONE | `out/proven-route/boot-check-gpu.json` | Re-run after changing boot arguments or extents |
| NX-007 | Loader/XNU QEMU entry gate | DONE with model limit | `out/proven-route/rebuild-20261205/qemu-loader/`; QEMU reaches XNU and expected GICR failure | Real-ADT GICR is unavailable in QEMU `virt` |
| NX-008 | First real-device HFSX mount | DONE | HFSX mount count advanced; files `184164 -> 185376` | None |
| NX-009 | launchd and core userspace | DONE | SpringBoard, backboardd, lsd and DataMigration logs | None |
| NX-010 | Restore GPU userspace components | DONE | Plugin SHA-256 `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` | None |
| NX-011 | Capture visible post-GPU lock screen | DONE | The user subsequently confirmed that the device entered iOS. The visible system state is no longer blocked by GPU; `docs/APP-MIGRATION-2026-12-05.md` records the app-completeness follow-up | Optional screenshot retention only |
| NX-012 | Independent efisp/Mu route | BLOCKED (regression; paused by owner) | `SmemStubDxe: no handles to connect`; `msbootpolicy.efi`; `Image not found` | Requires a Mu handle/protocol fix; do not mix with `boot_a` |
| NX-013 | Real-ADT QEMU smoke | BLOCKED / deferred | QEMU does not model `GICR@0x17080000`; expected `find_gicr_pe_base` panic | Owner deferred this repair |
| NX-014 | USB/Wi-Fi/audio/baseband/camera/back display | FROZEN | Owner decision | Resume only after a visible iOS system |
| NX-015 | Persistent Data and performance | FROZEN | Owner decision | Resume after visible iOS |
| NX-016 | Thermal, sustained GPU, camera and battery policy | OPEN / deferred | Hardware-specific implementation incomplete | Requires real-device runtime evidence |
| NX-017 | Remove failed boot, payload, QEMU and flash-work artifacts | DONE | Cleanup report `docs/CLEANUP-2026-12-01.md` | None |
| NX-018 | Tracked board/config/XNU-series profiles for both routes | DONE | `configs/routes/route-a/`, `configs/routes/route-b/`, `scripts/switch-route.sh` | Switch back to route A before unrelated commits |
| NX-019 | Restore WSL2 and rebuild Route A from the original IPSW | DONE, DEVICE RUN PENDING | `docs/WSL2-REBUILD-QEMU-2026-12-05.md`; rebuilt boot SHA-256 `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c`, which so far passed only the static and QEMU gates | The 2026-12-05 rebuilt boot has not been booted on the device; the device-proven image is still the 2026-11-23 `1417864756da79f2…`. Close only after a RAM-only `fastboot boot` of the rebuilt image is recorded |
| NX-020 | Fix the `vfs_mountroot -> calling setconf` hang | DONE | Mountroot was zeroed; the November postboot snapshot also had a zero-filled `/sbin/launchd`, causing process 1 `ENOEXEC`; the correct `ec2afaeb…` root was written through 39/39 extents, every readback matched, and the device cleared the process-1 panic; report `out/proven-route/root-extent-write-20261205-121828/report.json` | None |
| NX-021 | Restore all staged built-in apps | DEVICE WRITTEN, MIGRATION DID NOT RUN (logs); GATED2 STATIC-VALIDATED, WRITE PENDING | Fourth candidate `iosroot-NX741J-20H392-migration-gated-20261205.img`, SHA-256 `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61`, was written through 39 fixed extents. Report `out/proven-route/root-extent-write-20261205-142422/report.json` records `status=verified`, 39 extents, HFSX signature `HX`, and reset requested. The fix preserves matching 20H392 build state so `MIIsBuildUpgrade=false` and the migration sentinel is consulted, while removing rebuildable LaunchServices/IconState state. This proves the write only, not that migration completed. The 2026-12-06 readback `postboot-correct-hfs-20261205-125339.img` shows the boot took the erase-install branch (`MIIsBuildUpgrade: Did not find last build info`), with `Bundle/Application` missing, zero csstore files and a 1,536-byte `IconState.plist`, so neither migration nor the LaunchServices database build completed. The fifth candidate `iosroot-NX741J-20H392-gated2-20261206.img` (SHA-256 `068fd3bf2a35aaaf04c4b8d09254f031c5e3c7f81ddcb60b328f3a7d43d3679e`) keeps the GPU assets from the proven base and re-applies the migration gating; it passes fsck and `verify-proven-root.sh` and has not been written to the phone. | Read back the 39 extents after a 20-35 minute first-boot allowance (do not declare failure before 40 minutes), then audit the consumed sentinel, at least 32 installed app containers, `mobile_installation.log`, the rebuilt LaunchServices csstore, `IconState.plist`, and launch behavior. Do not edit `boot_a`, efisp, or GPT. |
| NX-022 | Accelerate 9008 and Android ADB root-image transfer | CODE COMPLETE / REAL-DEVICE BENCHMARK PENDING | `scripts/host/write-iosroot-extents-9008.ps1` now supports strict `TargetSha` verification while retaining `UsbReadback` as the safe default. `scripts/write-iosroot-device.ps1` uses staged `adb push` plus 8-thread `pinfile rawimport`; `scripts/read-iosroot-device.ps1` supports stream/pull readback with mandatory whole-image SHA-256. Offline copy/hash and PowerShell parse gates pass. See `docs/DEVICE-TRANSFER-PERFORMANCE.md`. | Run the 39-extent `TargetSha` test on a real 9008 connection before changing the default. Benchmark the Android path only after Android is restored; historical same-device rates were about 303 MB/s push and 1,440 MB/s 8-thread import, not a new measurement. |
| NX-023 | Create a self-contained DeepSeek Harness handoff archive | DONE | `docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md`, `docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md`, `docs/DEEPSEEK-HARNESS-2026-12-05.index.json`, and the generated document/script inventory | Keep the snapshot aligned with this ledger; large images, IPSWs, and reports remain outside Git and are referenced by absolute path and SHA-256 |

## Known issues and constraints

### Boot routes must remain isolated

1. The proven iOS development route is
   `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0`.
2. The data-a-live-compatible development operation is RAM-only:
   `fastboot boot loader-boot.img`.
3. Never write, erase, or `flashall` the boot partition as part of the RAM-only
   procedure.
4. The diagnostic route is
   `efisp -> rawdump -> Mu UEFI -> UniXNUDxe -> DarwinBoot`.
5. Do not leave a custom P7 efisp installed while diagnosing `boot_a`, and do
   not change `boot_a` while diagnosing Mu.
6. Switch all tracked files with
   `scripts/switch-route.sh route-a|route-b`; do not edit only `board.toml`.

### Mu route

The Mu failure is before DarwinBoot:

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

The observed zero-handle result makes protocol enumeration changes necessary.
Adding more boot images or retrying random flash combinations is not a
supported fix.

### QEMU model

The loader QEMU test is useful for the loader, payload, ADT, trust cache, and
XNU entry. It is not a model of NX741J UFS, GIC, display, touch, or PMGR. The
expected stop is:

```text
SWEET GIC: virtual timer INTID 27
panic: find_gicr_pe_base: cannot find GICR base for core 0 @pe_fiq.c:89
```

This is recorded as a model limitation, not an NX741J boot failure.

### Current host

The host is an AMD Ryzen 9 5950X with 16 cores / 32 logical processors.
`.wslconfig` deliberately gives WSL 16 vCPUs, 20 GB RAM, and 8 GB swap, leaving
the remaining CPU capacity and about 12 GiB RAM for Windows. WSL2 is running;
`vmcompute` and `hns` are active, and `scripts/check-wsl-env.sh` returns PASS.

Current read-only inspection reports:

```text
HypervisorPresent=True
VirtualizationFirmwareEnabled=True
NumberOfCores=16
NumberOfLogicalProcessors=32
```

When Hyper-V owns virtualization, WMI may report
`VMMonitorModeExtensions=False` and
`SecondLevelAddressTranslationExtensions=False`; that is not evidence that
firmware virtualization is disabled. Runtime WSL2 startup, service state, and
the environment gate are authoritative.

## Questions and assumptions

| Question | Current answer |
|---|---|
| Is the phone currently running iOS? | The user confirmed a visible iOS boot. The staged-app repair was then written and the device was reset into iOS; use a new readback for any later runtime claim. |
| Did the fourth migration-gated write prove that all 32 staged apps were restored? | No. It proves 39/39 fixed extents were written and verified plus HFSX signature and reset. First-boot migration, LaunchServices rebuild, and app launch still require a device readback. |
| How long should first boot be allowed before calling migration a failure? | Existing evidence is about 2-5 minutes with an existing LaunchServices database and about 15-19 minutes when rebuilding from scratch. For app migration plus containers and database rebuild, allow 20-35 minutes and investigate only after 40 minutes. |
| Is `TargetSha` now the default 9008 verification? | No. It is implemented and offline-tested, but `UsbReadback` remains the default until all 39 extents pass `TargetSha` on the real device. |
| Are the staged app executables trusted? | All 32 staged main executables matched the actual payload trust cache during the completed audit. If a future log says `NOT in the trust cache`, fix the trust chain rather than silently enabling `SystemAppMigratorIgnoreAppsNotInTrustCache`. |
| Did launchd and SpringBoard run after the proven write? | Yes, proven from live HFSX logs. |
| Does that prove a rendered lock screen? | No. It proves userspace execution; visible output after the GPU repair still needs capture. |
| Is `iosroot-GOLDEN.img` a build input? | No. The route builds from the original-IPSW root. |
| Are `boot_a` and efisp route interchangeable? | No. They are independent entry mechanisms with different failure domains. |
| Is QEMU's GICR panic a product regression? | No. QEMU `virt` lacks the physical GICR address used by the real ADT. |
| Can failed raw 9008 reads be discarded? | The transient `flash-work` copies were removed; successful hashes, reports and minimal evidence remain. |
| Is the route-B profile identical to the 11-22 board snapshot? | No. It keeps the later fixed root LBA, `native-ufs-noverify=1`, and the Mu lock patch; the raw snapshot is retained under `docs/route-b/`. |

## Successful hashes

| Artifact | SHA-256 |
|---|---|
| 2026-11-22 original root built from the IPSW | `7fd949bb026ef84d22bf316f28c41234358e41c65e4f393e1a3d1ffe1731b6ea` |
| 2026-11-22 first patched root | `dd7dee484eee2faf03484f5c9726682ed562fe7163dd3a362d167454df280ac4` |
| 2026-11-22 GPU target root | `dc0a1d9fb4c7eefe1c8a36d7e1a2684a86d7d8f402340a08e98f2a88436e51b1` |
| 2026-11-23 device-proven payload | `e701e8a04b2db0786813f5b5daf734b0790dede279e932f5c76baee30542629e` |
| 2026-11-23 device-proven `boot_a` | `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398` |
| Metal plugin | `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` |
| Stock efisp | `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` |
| Android restore `boot_a` | `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` |
| 2026-12-05 base root from the original IPSW | `b2eaefb9f80937bdabdaa9ac3374817de3a47a2a2d4142137d6e9024a9a70307` |
| 2026-12-05 patched-root candidate | `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4` |
| 2026-12-05 payload candidate | `78190204a5625ce3fe5f8489964fc1da29bf6b56226132721f9bc24daf36e5c4` |
| 2026-12-05 boot candidate | `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c` |
| 2026-12-05 migration-gated root image | `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61` |
| 2026-12-05 fourth-extent write report | `BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561` |

## Evidence and operational documents

- [BOOT-ROUTES.md](BOOT-ROUTES.md) - exact steps for both entry routes.
- [ROUTES-CONSOLIDATED-2026-12-04.md](ROUTES-CONSOLIDATED-2026-12-04.md) - consolidated status and regression boundary.
- [ROUTE-B-CONTINUE-2026-12-04.md](ROUTE-B-CONTINUE-2026-12-04.md) - paused Route B resume procedure.
- [PROVEN-ROUTE-2026-11-23.md](PROVEN-ROUTE-2026-11-23.md) - root,
  payload, GPU and 9008 install evidence.
- [POSTBOOT-LOG-2026-11-23.md](POSTBOOT-LOG-2026-11-23.md) - HFSX and
  userspace log evidence.
- [CLEANUP-2026-12-01.md](CLEANUP-2026-12-01.md) - removed failed artifacts
  and retained successful assets.
- [EFISP-ROUTE-ANALYSIS.md](EFISP-ROUTE-ANALYSIS.md) - efisp constraints and
  rollback.
- [QEMU-MODEL.md](QEMU-MODEL.md) - what the QEMU test does and does not model.
- [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md) -
  WSL2 host state, original-IPSW rebuild, fixes, and QEMU evidence.
- [APP-MIGRATION-2026-12-05.md](APP-MIGRATION-2026-12-05.md) - staged built-in
  app migration, Home Screen repair, and the verified 39-extent write.
- [DEVICE-TRANSFER-PERFORMANCE.md](DEVICE-TRANSFER-PERFORMANCE.md) - high-throughput
  9008 and ADB transfer paths, safety gates, and the real-device tests still due.
- [DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md](DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md) -
  self-contained continuation brief, commands, evidence, open questions, and
  hard constraints.
