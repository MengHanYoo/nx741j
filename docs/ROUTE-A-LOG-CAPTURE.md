# Route A log capture (2026-12-05)

The official [log capture](https://unixnu.com/zh/porting/log-capture) page assumes
the UEFI vehicle: a firmware exporter (`AdvancedLogDxe` + Tools -> Advanced
Logger QR), a persistent kernel log region with a Linux/recovery reader, and an
automatic reboot loop. Route A has none of those, so this note maps each official
stage to what Route A actually offers and shows how to collect it.

| Official stage | Route A today | Status |
|---|---|---|
| UEFI menu + Advanced Logger QR | no UEFI: the loader shim draws its own progress lines on the panel | not applicable |
| XNU entry: UART or on-screen diagnostic | framebuffer console (patch 0010) plus the loader's screen log; kernel console also copied into an in-RAM `NXLOG1` ring (patch 0021) | available |
| Panic screen / last checkpoint | panic screen to the panel, `NXLOG1` keeps the console text | available |
| Persistent log region + reader | none: the ring dies with RAM; the only persisted evidence is what the booted iOS itself writes into the pinned root image | partial |
| Automatic loop | none: every cycle is a manual 9008 boot + extent readback | missing |

## What can be collected today

`scripts/read-route-log.py` has two sources:

```sh
# after a 9008 extent readback produced a 16 GiB root image
python3 scripts/read-route-log.py --image out/.../postboot.img --out out/proven-route/logs

# from a RAM dump, if one is ever taken: finds the NXLOG1 buffer (0x20000 bytes,
# magic at +0, length at +8, text at +12)
python3 scripts/read-route-log.py --ram-dump ram.bin --out out/proven-route/logs
```

The image mode mounts read-only (loading the out-of-tree `hfsplus` module when
needed), copies the matching files out and writes `manifest.json` with sizes and
SHA-256 so the run can be attached to a porting record.

Sample run against the 2026-12-05 postboot image:

```text
private/var/installd/Library/Logs/MobileInstallation/mobile_installation.log.0   2304 B
private/var/db/diagnostics/logd.0.log                                           1023 B
Library/Logs/AKSSetup.log                                                       5018 B
Library/Logs/lockdownd.log                                                      7392 B
```

Those four files are what proved the erase-install branch of `MIIsBuildUpgrade`
(`docs/APP-MIGRATION-2026-12-05.md`); the same collector now makes that evidence
reproducible instead of ad hoc.

## Why there is no persistent kernel log yet

`patches/xnu/0021-console-log-capture.patch` keeps the console in kernel RAM and
has no flush path: `nxl_console_sync()` only cleans caches so a panic dump can be
read from a memory image. Writing it into the pinned root needs a kernel-side
writer on top of `sweet_ufs` (which would have to grow a write path) plus a
reserved block range, exactly the shape of the official "persistent logs" step.

The ADT already has a slot for it: `mkadt_nx741j.py --log-extents` emits
`/chosen/pandora-log-extents`, and `slot.py` knows the `pandora-log-extents`
property, so a writer can be added without changing the boot layout.

## Next actions

0. （已完成 2026-12-06）采集器补上 `Library/Logs/*.log.[0-9]*` 与 `private/var/logs/*.log`，manifest 增加 `panic_count`/`panics`；gated3 首启实测收集到 5 个日志、0 个 panic，见 `docs/BOOT-CHAIN-LOG-2026-12-06.md`。
1. Implement the loader/kernel write of `NXLOG1` into `pandora-log-extents`
   (one 4 KiB-aligned region, boot-id header), then read it back with the same
   extent reader used for the root.
2. Add a `--cycle` mode to the collector that drives 9008 boot + readback +
   extraction and writes one evidence directory per boot id.
3. Keep the on-screen console as the fallback: it is the only channel that works
   when the root itself fails to mount.
