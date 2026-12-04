# Route A profile

`ABL -> boot_a -> SWEETXNU -> XNU -> HFSX ufsroot0` is the default and
device-proven route.

The active copies are:

```text
board.toml
configs/nx741j_defconfig
patches/xnu/series
```

Restore them with:

```sh
scripts/switch-route.sh route-a
```

The route keeps the data-a-live `sweet_ufs` personality, the display/HID/CPU
patches, and the `postprocess-ios-adt.py` fixed-extent ADT policy. It does not
select `ShengUfs`, `VirtioMmioBlock`, `VerifiedRoot`, or `ArmSmmu4K`.
