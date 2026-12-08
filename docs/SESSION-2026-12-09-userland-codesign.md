# Session 2026-12-08/09 — iOS userland entry and code-signing gates

Target: Nubia Z80 Ultra NX741J (SM8850), porting UniXNU / iOS 16.7.16 (20H392, iPhone10,3 / D22AP).
Everything below was driven by the official porting docs (`https://unixnu.com/zh/porting/`) and the
reference port `yechenan/data-a-live` (Xiaomi 17 Pro "pandora", SM8850).

## Result in one line

The boot chain now reaches **launchd with dyld loaded and `proc_init` entered**; the remaining blocker is
per-page code-signature validation on the stock root filesystem
(`CS_KILLED initproc failed to start -- namespace 3 subcode 0x2`), which this session disabled.

## Stage progress (official seven bring-up stages)

| # | Stage | State | Evidence |
|---|---|---|---|
| 1 | UEFI | done | enters UniXNU from ABL |
| 2 | Boot manager | done | menu → loader → DarwinBoot |
| 3 | Payload | done | ADT (`crypto-hash-method`, `lp-sip0/1`, `manifest-properties`), TrustCache placeholder, `kernel_args` |
| 4 | DarwinBoot | done | QEMU gate passed repeatedly (`NXF: hook returned`, `NXF:2 started AppleCLCD`) |
| 5 | Kernel entry | done | security extensions load, AMFI early init, trust-cache guard |
| 6 | Storage / root mount | done | HFSX mounted read-only, `AUTHERR=25 RO=1 OWNER=1` |
| 7 | Userland | in progress | launchd + dyld loaded and validated, AMFI denials relaxed, page validation last gate |

## Code-signing gates relaxed this session

All four were found from device logs, not guessed. Each is guarded by the
`cs_enforcement_disable=1` boot argument so the default behaviour is unchanged.

| Gate | File | Change |
|---|---|---|
| AMFI exec policy denial (`EXEC_EXIT_REASON_SECURITY_POLICY`, namespace 9 code 0x8) | `bsd/kern/kern_exec.c` | `imgp->ip_mac_return != 0` is logged and cleared instead of killing launchd |
| taskgated upcall unavailable (first exec has no taskgated) | `bsd/kern/kern_exec.c` | the `default:` branch of the taskgated switch continues the exec |
| AMFI vnode signature denial (`AMFI: code signature validation failed`) | `security/mac_vfs.c` | the MAC hook still runs (so the built-in provider can set `cs_flags`), but the denial and the fatal description are cleared |
| Invalid code page → `CS_KILLED` (`namespace 3 subcode 0x2`) | `bsd/kern/kern_cs.c` | `cs_invalid_page()` returns 0 |

The `cs_enforcement_disable` value is parsed locally in each file (`nx741j_cs_enforcement_disabled()`),
because `cs_enforcement_disabled` in `kern_codesigning.c` is `static` and not linkable from `kern_exec.c`.

## Built-in AMFI provider (ported from the reference port)

Ported `0025-sweet-builtin-amfi-no-entitlements` and the `0035`/`0036` hunks:

* `bsd/kern/sweet_amfi.c` — registers the AMFI interface, grants no entitlements, keeps the TrustCache
  interface at version 0, sets `CS_SIGNED` and (on the root filesystem) `CS_PLATFORM_BINARY`;
* `iokit/Kernel/arm/SweetEntitlements.cpp` — XML entitlements to `OSDictionary` helper used by the stub;
* `libkern/amfi/amfi.c` — a second `amfi_interface_register()` is ignored instead of panicking, so the
  built-in provider (registered at `EARLY_BOOT`) wins over the prelinked original AMFI.

The original `com.apple.driver.AppleMobileFileIntegrity` cannot be removed from the prelink: excluding it
fails the prelink with `Kernel target 0xfffffff005704150 has 0 native address candidates`, i.e. another
component binds a symbol inside the AMFI text segment.

## New observability: live console mailbox

The panic mailbox (`rawdump`, LUN0 LBA 4743976) and the persistent NXLOG region are both written **only on
panic**, so a boot that hangs or keeps running left 9008 reads stale and the only log was a photograph.

`osfmk/console/video_console.c` now keeps its own 4 KB console ring fed from `vcputc_options()` and flushes
a live snapshot to the mailbox every 8192 characters:

```
NX741J MAILBOX v1
PANIC: (none - live console snapshot)   <- or the real panic text
AUTHERR=25 RO=1 OWNER=1
CONSOLE: vcputc_calls=... paints=...
--- console ---
<last 4 KB of console text>
```

This is what produced the exact failure line
`PANIC: CS_KILLED initproc failed to start -- exit reason namespace 3 subcode 0x2`
instead of a screenshot.

## Build/CI notes

* Kernel: `UNIXNU_EARLY_SECURITY_INIT='com.apple.driver.AppleMobileFileIntegrity=0xfffffff00570b798'`
  (the original-VA form; the emitter subtracts `0x1000000`) — the merged board spec does not carry
  `[kernel.prelink]` values, so environment overrides are used.
* `UNIXNU_PRELINK_EXCLUDE` was added to `scripts/unixnu/kernel.py` for the same reason (currently unused).
* QEMU gate: used until the device reached launchd; then disabled at the operator's request so iterations
  are build → flash only.

## Device state at end of session

Stock Android restored and verified booting:

| Item | Value |
|---|---|
| `boot_a` | stock `3d988255d51fdaf7` |
| `vbmeta_a` | stock `7abfe2b1bcccd562` |
| `misc` | zeroed (verified `ad7facb2…`) |

Last test image built: `61e13782c68ff2b2` (contains the `cs_invalid_page` relaxation, not yet verified on
device).

## Next steps

1. Flash `61e13782c68ff2b2`, read the mailbox, confirm launchd survives page validation;
2. Expect the next wall at dyld shared cache / launchd job loading;
3. Then the untouched stages: display (glyph doubling), input (`pandora_touch_gpio117=0`), GPU/Metal,
   USB log channel, network/BT/power, baseband;
4. Records still owed: `porting.toml` per-section revisions, UFS persistence/performance measurements.

## Provenance

* Docs: `https://unixnu.com/zh/porting/` (57 pages crawled locally)
* Reference port: `https://github.com/yechenan/data-a-live`
* Kernel source diff for this session: `patches/xnu/0037-nx741j-bringup-codesign-relaxations.patch`
