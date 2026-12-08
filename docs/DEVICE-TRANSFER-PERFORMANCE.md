# Device transfer performance

## Scope

These controls apply to the proven NX741J root image only. They do not change
`boot_a`, efisp, GPT, the 39 pinned `userdata` extents, or the boot route.

The host side is not the bottleneck. The `E:` NVMe partition has previously
measured about 8.5 GiB/s sequential read, while the phone USB link delivered
about 303 MB/s for `adb push` and 256 MB/s for the 9008 extent write.

## 9008

The Firehose target reports `MaxPayloadSizeToTargetInBytes=1048576`; 1 MiB is
already the device-advertised ceiling. The remaining large cost after a write
is the second full USB readback.

The writer now supports two verification modes:

| Mode | Verification | Use |
|---|---|---|
| `UsbReadback` | Reads all 39 ranges back over USB and hashes them | Safe default |
| `TargetSha` | Sends a 32-byte expected digest, asks the target to run `getsha256digest`, and compares the returned digest | Fast mode after physical-device validation |

`TargetSha` does not trust log text alone. It requires:

1. a zero exit code from `fh_loader`;
2. the `verify_programming computed FROM TARGET` evidence line;
3. a parsed 64-digit target SHA-256;
4. an exact match with the source range.

The option set is supported by the local `fh_loader.exe`
(`23.06.20.17.11`). An offline simulation confirmed that
`--generatesha256file --digestsperfilename=...` writes the raw 32-byte SHA-256.

```powershell
$repo = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j'
$extents = 'E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json'
$image = 'E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img'

powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\host\write-iosroot-extents-9008.ps1" `
  -Image $image -ExtentsJson $extents `
  -ExpectedSha256 'b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61' `
  -VerifyMode TargetSha
```

Keep `UsbReadback` as the default until `TargetSha` has completed at least one
full 39-extent write on the phone and its report contains target-side digest
evidence for all 39 ranges.

## Android ADB write

The fast path is deliberately two-stage:

```text
adb push 16 GiB to /data/local/tmp
        -> pinfile rawimport with 8 parallel workers
        -> mandatory full pinfile rawhash
```

This avoids the old `adb exec-in | pinfile rawwrite` pipeline, which was about
55 MB/s. The same phone previously measured about 303 MB/s for the upload and
1,440 MB/s for the eight-thread raw import.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\write-iosroot-device.ps1" `
  -Image $image -ExtentsJson $extents -Write -ImportThreads 8
```

The upload is checked by size and, by default, by a full device-side
`sha256sum`. `-SkipStageHash` removes that extra 16 GiB read from the phone.
The full post-import `rawhash` and the HFSX signature check remain mandatory,
so a damaged transfer still fails instead of being accepted.

Start with eight import threads. Compare 4, 8, and 16 only on the actual phone;
there is no reason to assume that 16 or 64 threads improve UFS throughput.

## Android ADB read

The default stream mode is:

```text
adb exec-out pinfile rawread ... > local.part
```

For a published image, skipping the redundant device hash is safe because the
host hash is compared with the published SHA-256:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\read-iosroot-device.ps1" `
  -OutImage E:\default-workspace\z80u-collect\iosroot-readback.img `
  -ExpectedSha256 'b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61' `
  -SkipDeviceHash
```

`-ReadMode Pull` first writes the raw readback to Android temporary storage and
then uses `adb pull`. It performs two phone-side transfers, so use it only when
a measured `exec-out` stream is slower than roughly half the link speed.

## USB and host checks

The phone has previously enumerated through
`Port_#0006.Hub_#0002`, parent `USB\ROOT_HUB30\5&2c35141&0&0`, on the AMD
`43EE` xHCI controller. That same path has reached SuperSpeed ADB throughput.
Use a direct rear USB port and a known 10 Gb/s cable; avoid unpowered hubs.

Do not run another large scan, hash, build, or copy on `E:` during a transfer.
The scripts report each phase separately so a host-storage regression can be
distinguished from an ADB or Firehose regression.

