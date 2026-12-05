# NX741J proven RAM-only loader / NX741J 已验证内存启动加载器

This directory is the self-contained `ABL -> boot_a` RAM-only route used by
data-a-live. It embeds a `SWEETXNU` payload in an arm64 `Image`, wraps that
Image in an Android boot v4 header, and is started with `fastboot boot`.

本目录是 data-a-live 风格的完整 `ABL -> boot_a` 内存启动代码：把
`SWEETXNU` 载荷嵌入 arm64 `Image`，再封装为 Android boot v4 镜像，通过
`fastboot boot` 临时加载。

## Build / 构建

```sh
ROOT_EXTENTS=/path/to/pinfile-extents.json \
FW_EXTENTS=/path/to/iosfw-extents.json \
KERNEL=/path/to/k39-amfi.macho \
TRUSTCACHE="/opt/work/ipsw/Firmware/087-86698-044.dmg.trustcache+/opt/work/gpu/metal-out/plat/plugin.trst /opt/work/ipsw/Firmware/087-86593-047.dmg.trustcache+/opt/work/ipsw/Firmware/087-86715-047.dmg.trustcache" \
D22AP_ADT=/opt/work/ipsw/d22ap.adt \
./proven-loader/build-payload.sh out/proven-payload \
  "ufsrw=1 rootrw=1 unentitled_ios_sim_launch=1 ignition_level=1 \
   launchd_unsecure_cache=1 wdt=-1 sweetfb_fill=1 pandora_scanout=0 \
   pandora_touch_gpio117=0 pandora_gpu=14 pandora_gpu_metal=1"

PAYLOAD=out/proven-payload/payload.bin \
  ./proven-loader/build-posix.sh out/proven-payload
```

Outputs / 产物:

```text
out/proven-payload/phone.adt
out/proven-payload/payload.bin
out/proven-payload/Image
out/proven-payload/loader-boot.img
```

## Run / 运行

Use RAM-only boot. Never flash the boot partition for this flow.

只做内存启动。该流程绝不刷写 boot 分区。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/host/fastboot-boot-proven.ps1
```

or directly / 或直接执行:

```text
fastboot boot out/proven-payload/loader-boot.img
```

## Verification / 验证

```sh
python3 ../scripts/check-proven-route.py \
  --boot out/proven-payload/loader-boot.img \
  --root /path/to/proven-root.img \
  --extents /path/to/pinfile-extents.json \
  --fw-extents /path/to/iosfw-extents.json \
  --adt-tools tools
```

The static gate checks Android boot v4, zero ramdisk, ARM64 Image size,
`SWEETXNU`, all segments, root/firmware extent mappings, boot arguments, trust
caches and the HFSX root hash. `verify-proven-root.sh` additionally requires
the pinned non-zero `/sbin/launchd`, so an internally consistent postboot
snapshot cannot be flashed if process 1 would fail with `ENOEXEC`.

静态闸门检查 Android boot v4、无 ramdisk、ARM64 Image 大小、`SWEETXNU`、
全部段、根卷/固件 extent、启动参数、trust cache 和 HFSX 根卷哈希。
`verify-proven-root.sh` 还会校验固定且非零的 `/sbin/launchd`，防止把
进程 1 会因 `ENOEXEC` 失败的“整卷自洽”后启动快照写回设备。

This route does not use Mu, rawdump, P7, UniXNUDxe or DarwinBoot.

这条路线不使用 Mu、rawdump、P7、UniXNUDxe 或 DarwinBoot。
