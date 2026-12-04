# Route B profile

`efisp -> rawdump -> Mu UEFI -> DarwinBoot -> NativeUfs/APFS` is the independent
official UEFI diagnostic route. **It is paused by the owner.**

This profile preserves the 2026-11-22/24 working configuration:

- ShengUfs, VirtioMmioBlock, VerifiedRoot and ArmSmmu4K selected;
- native UFS/PMGR arguments and fixed diagnostic root LBA;
- UFS 0022/0023 XNU patches instead of the route-A display/HID/CPU series;
- `CONFIG_XNU_NATIVE_UFS=y`;
- the Mu `CoreLocateHandleBuffer` lock patch.

Switch with:

```sh
scripts/switch-route.sh route-b
scripts/switch-route.sh status
```

The exact upstream `2026-11-22` board snapshot remains at
[`docs/route-b/board-2026-11-22.toml`](../../../docs/route-b/board-2026-11-22.toml)
for comparison. The active route-B profile is the later working form that
contains `nxroot-lba=246662139`, `native-ufs-noverify=1`, and the required
firmware patch which the raw snapshot did not yet list.

Route B must never write `boot_a`. Writing rawdump/efisp requires a fresh GPT
and base-hash audit.
