# NX741J 两条启动路线

更新时间：2026-12-05

手机有两个互相独立的入口，必须分开诊断和测试。

> 2026-12-04 整合视图：[ROUTES-CONSOLIDATED-2026-12-04.md](ROUTES-CONSOLIDATED-2026-12-04.md)。
> 路线 B 不是只卡在 Mu：2026-11-22 曾到 `published=2`，当前 Mu BDS 失败是回归。
> **路线 B 已由用户暂停：当前不要投入 Mu 句柄枚举。**
> 2026-12-05：Route A 已从原始 20H392 IPSW 重新构建并通过静态/QEMU 闸门；
> 新候选尚未上机，详见
> [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md)。
> 同日用原始 extent 表恢复 `ufsroot0` 时发现 11 月抓取的后启动快照
> `/sbin/launchd` 已全零；现已加入进程 1 内容闸门并改用原始 IPSW 重建的
> `ec2afaeb…` 根卷，详见下文“`calling setconf` 恢复”。

| 路线 | 入口 | 当前用途 | 状态 |
|---|---|---|---|
| A | `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0` | 已验证的 iOS 开发路线 | 用户态已证明；GPU 修复后的可见画面待确认 |
| B | `efisp P7 -> rawdump payload + Mu FD -> BDS -> UniXNUDxe -> DarwinBoot` | 固件诊断路线 | 阻塞在 Mu |

测试 `boot_a` 时不要保留自研 P7 efisp；测试 Mu 时不要同时修改
`boot_a`。

两条路线都已有独立的 board/config/XNU patch series profile：

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-a
scripts/switch-route.sh route-b
```

仓库默认是路线 A；路线 B 已由用户暂停。

## 路线 A：ABL -> boot_a

### 启动图

```text
XBL / ABL
  -> Android boot v4 header
  -> NX741J arm64 Image loader
  -> 内嵌 SWEETXNU payload
  -> XNU 8796.141.3
  -> 固定 39-extent HFSX
  -> ufsroot0
  -> launchd / SpringBoard
```

该 Image 只包含内核，不带 Android ramdisk，也不包含 Mu 固件卷。payload
包含内核、ADT、trust cache、启动参数、固定根卷 extent 和可选的
`pandora-fw-extents`。

### 源码位置

| 路径 | 用途 |
|---|---|
| `proven-loader/start.S` | arm64 入口与异常状态 |
| `proven-loader/loader.c` | 可重定位 loader、参数交接和控制台 |
| `proven-loader/payload.S` | 将 SWEETXNU 嵌入 arm64 Image |
| `proven-loader/tools/mkadt_nx741j.py` | 生成 NX741J ADT |
| `proven-loader/tools/mkpayload.py` | 生成 SWEETXNU |
| `proven-loader/tools/mkbootimg_v4.py` | 生成 Android boot v4 |
| `scripts/build-proven-route.sh` | 完整根卷、payload、boot 构建 |
| `scripts/check-proven-route.py` | 启动镜像/根卷/extent 静态闸门 |
| `scripts/run-proven-loader-qemu.sh` | loader/XNU QEMU 入口检查 |
| `scripts/host/fastboot-boot-proven.ps1` | 固定哈希的 RAM-only 启动 |

### 构建

在 WSL root 环境执行：

```sh
cd /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j
sudo ./scripts/build-proven-route.sh
```

脚本顶部声明的默认输入：

| 输入 | 默认值或环境变量 |
|---|---|
| 原始 IPSW HFSX 根卷 | `BASE_ROOT` |
| 修补后的根卷 | `ROOT` |
| 本地可写工作根卷 | `ROOT_STAGE`，默认 `/var/tmp/<ROOT basename>` |
| 固定 extent 表 | `EXTENTS` |
| 预链接 XNU | `KERNEL` |
| iPhone X 产品树 | `D22AP_ADT` |
| trust cache | 来自固定 IPSW 与 Metal 插件 |
| userdata 边界 | `USERDATA_FIRST=4875048`、`USERDATA_LAST=248838138` |

如果 `BASE_ROOT` 不存在，脚本会调用 `scripts/build-iosroot-nx741j.sh`，
从原始 20H392 IPSW 重建；不会用旧的 `iosroot-GOLDEN.img` 顶替。

脚本会：

1. 若本地 `ROOT_STAGE` 不存在，从原始 IPSW 根卷复制到 Linux 本地文件系统；
2. 加入 MobileGestalt、launchd/SpringBoard 和 GPU 修复；
3. 通过固定 extent 表解析 `iosfw.img`；
4. 构建 SWEETXNU payload 与 `loader-boot.img`；
5. 跑静态闸门；
6. 输出精确根卷写入差异。
7. 全部检查通过后才发布到 E 盘的 `ROOT`，不会覆盖不同哈希的旧成品。

WSL 上应使用 `mount -o loop,force`。显式的 `loop,rw` 组合可能被挂载助手
降级为只读；脚本会在修改前检查实际挂载选项并 fail-closed。

典型产物：

```text
out/proven-route/loader-boot.img
out/proven-route/payload.img
out/proven-route/boot-check.json
out/proven-route/root-delta.json
out/proven-route/root-delta/
```

### 静态闸门

`build-proven-route.sh` 会自动调用。对已有产物单独执行：

```sh
python3 scripts/check-proven-route.py \
  --boot out/proven-route/loader-boot.img \
  --root /path/to/iosroot-NX741J-20H392-proven-20261122.img \
  --extents /path/to/nx741j-iosroot-extents-20261122.json \
  --fw-extents out/proven-route/iosfw-extents.json \
  --adt-tools proven-loader/tools \
  --json-out out/proven-route/boot-check.json
```

闸门会拒绝：

- 非 v4 boot header；
- 非 arm64 Image；
- 非零 Android ramdisk；
- 缺少 `SWEETXNU`；
- 段边界错误；
- 过期物理根卷/固件映射；
- trust cache 缺失；
- 启动参数错误；
- 根卷或 extent 提取不一致。

### QEMU 入口闸门

```sh
sudo ./scripts/run-proven-loader-qemu.sh 90
```

预期是 loader 和 XNU 能执行，随后在 `find_gicr_pe_base` 停止，因为
QEMU `virt` 不模拟 NX741J 的 `GICR@0x17080000`。这是模型边界，不是真机通过。
需要保留旧证据时，用 `EVIDENCE` 和 `WORK` 指向新目录：

```sh
sudo env BOOT_OUT=/path/to/build \
  EVIDENCE=/path/to/new-qemu-evidence \
  WORK=/var/tmp/new-qemu-work \
  ./scripts/run-proven-loader-qemu.sh 90
```

### RAM-only 启动

data-a-live 兼容的开发方式是：

```text
fastboot boot <boot-image>
```

镜像只加载到内存，不写入分区。

启动固定已验证镜像：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1
```

启动刚构建的新镜像时，显式计算并传入哈希：

```powershell
$image = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\loader-boot.img'
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $image).Hash.ToLowerInvariant()
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1 `
  -Image $image -ExpectedSha256 $hash
```

脚本会：

1. 校验镜像哈希；
2. 等待且只允许一个 fastboot 设备；
3. 校验 product 包含 `NX741J`；
4. 只执行 `fastboot boot`；
5. 在报告里记录 `partition_write = false`。

如果设备没有进入 fastboot，脚本直接失败并且不修改手机。等待超时不等于
可以刷写 boot 分区。

### 已安装 boot_a 的历史证据

该路线也通过 9008 完整写入并回读：

- 根卷差异：9 个区、13 个块；
- GPU 修复差异：41 个区、5,594 个块；
- 恢复原厂 efisp；
- 写入并回读 `boot_a`；
- boot SHA-256：
  `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398`；
- 报告：
  `out/proven-route/device-write-20261123-002700/write-report.json`。

`scripts/host/write-proven-route-9008.ps1` 是恢复/安装工具，不是日常开发
启动器。只应在重新审计 live GPT、并明确要写设备时使用。日常路线始终是
`fastboot boot`。

### `calling setconf` 恢复

如果内核停在：

```text
bsd_init:vfs_mountroot->bsd_init:calling setconf
```

先只读检查第一个固定 root extent。该故障已确认是 Android 在两次 iOS
启动之间使用 `userdata`，清零了 pinned HFSX；此时重新构建或刷 `boot_a`
不会修复挂载。

2026-12-05 的实测：

- 根镜像：
  `iosroot-artifacts/iosroot-NX741J-20H392-proven-20261205.img`，
  17,179,869,184 字节；
- 镜像 SHA-256：
  `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4`；
- 39 个 extent，范围 `userdata` LBA 4,875,048..248,838,138；
- `/sbin/launchd` SHA-256 必须为
  `12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c`；
- 旧的 `postboot-hfs-staged.img`（`dc0a1d9f…`）虽然整卷自洽，但
  `/sbin/launchd` 已被清零，进程 1 执行时返回 `ENOEXEC`，禁止使用。
- 2026-12-05 已用正确根卷写回 39/39 段并逐段匹配，HFSX `HX`，随后复位；
  报告：`out/proven-route/root-extent-write-20261205-121828/report.json`。
  真机已越过旧的进程 1 panic，显示 Apple logo；当前无 USB 第 7 步枚举。

设备处于 9008，且当前 Firehose 会话已加载时，只读预检：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\write-iosroot-extents-9008.ps1 `
  -Image E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-proven-20261205.img `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json `
  -PreflightOnly -SkipSahara -SkipConfigure
```

预检吻合后执行完整恢复：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\write-iosroot-extents-9008.ps1 `
  -Image E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-proven-20261205.img `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json `
  -SkipSahara -SkipConfigure
```

该工具只写固定 extent 覆盖的 `userdata` 块；不改 GPT、`boot_a`、`efisp`
或 extent 外区域。写入前会通过 `scripts/verify-proven-root.sh` 校验
`/sbin/launchd` 内容。复位后应先寻找 `BSD root: ufsroot0` 和
`hfs: mounted iOSRoot`，并确认进程 1 不再返回 `ENOEXEC`。

### 运行证据

从实际 pinned HFSX 读回的日志包含：

```text
Successfully spawned SpringBoard[26] because system support
Successfully spawned backboardd[56] because speculative
Successfully spawned lsd[...] because ipc (mach)
com.apple.datamigrator exited due to exit(0)
```

HFSX 文件数从 184,164 增至 185,376。这证明根卷挂载和用户态运行。GPU 修复
后的可见锁屏仍是当前待办。

## 路线 B：efisp -> Mu UEFI

### 启动图

```text
ABL
  -> efisp P7 PE loader
  -> rawdump + 0: 64 MiB UniXNU payload
  -> rawdump + 64 MiB: 4 MiB SILICIUM_UEFI.fd
  -> 将 FV 复制到 0xFF300000
  -> 屏蔽中断、关闭 MMU/cache、跳入 Mu
  -> BDS
  -> UniXNUDxe
  -> UniXNU.efi
  -> DarwinBoot
  -> XNU
```

该路线不使用 `boot_a`。

### 源码与产物

| 路径 | 用途 |
|---|---|
| `loader/p7.c` | 当前 efisp loader |
| `loader/build-p7.sh` | 构建 PE32+ loader |
| `loader/images/efisp-p7.img` | 3 MiB efisp 镜像 |
| `scripts/host/flash-rawdump-9008.ps1` | 写 payload 与 4 MiB FD |
| `scripts/host/flash-boota-9008.ps1` | 通用 Firehose 写/读工具 |
| `package/firmware-overlay/` | 板级 Mu/UEFI 改动 |
| `docs/EFISP-ROUTE-ANALYSIS.md` | 布局、信任边界与回滚 |

### 构建

使用正常固件闸门构建 UEFI：

```sh
sudo ./scripts/build-and-test.sh /path/to/UniXNU
```

构建或检查 P7 loader：

```sh
cd loader
./build-p7.sh
sha256sum images/efisp-p7.img
```

所需镜像：

| 镜像 | 大小 | 布局 |
|---|---:|---|
| UniXNU payload | 必须正好 64 MiB | rawdump + 0 |
| `SILICIUM_UEFI.fd` | 必须正好 4 MiB | rawdump + 64 MiB |
| `efisp-p7.img` | 3 MiB | efisp 分区 |

### 写入顺序

这是 9008 诊断路线。保持同一个 Firehose 会话并逐区校验：

1. payload 写入 LUN0 sector `4743976`；
2. FD 写入 LUN0 sector `4760360`；
3. `efisp-p7.img` 写入 LUN4 sector `748894`；
4. 回读三个区域；
5. 所有哈希一致后才能复位。

前两个区域的仓库工具：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts\host\flash-rawdump-9008.ps1 `
  -Payload <64-MiB-payload.img> -Fd <4-MiB-SILICIUM_UEFI.fd> -NoReboot
```

efisp 写入工具：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts\host\flash-boota-9008.ps1 `
  -Img loader\images\efisp-p7.img `
  -StartSector 748894 -Label efisp -Lun 4 -PartitionBytes 3145728 `
  -SkipSahara -SkipConfigure -NoReboot
```

`flash-boota-9008.ps1` 是历史命名的通用 Firehose 写工具；第二条命令明确写
`efisp`，不会写 `boot_a`。

### 当前阻塞

当前路线能进入 Mu，但在 DarwinBoot 前停止：

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

Mu 的 `LocateHandleBuffer(AllHandles, ...)` 返回 0。继续添加模块或随机更换
镜像不能替代修复 Mu 的句柄/协议初始化。

### 回滚

必须保留原厂 efisp：

```text
SHA-256 4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17
大小    3145728 bytes
```

写回同一 efisp 位置，回读一致后复位。构建输出目录不能作为唯一备份。

## 恢复边界

1. RAM-only 路线失败：断电重启；没有写分区。
2. 已安装 `boot_a` 路线失败：通过 9008 写回 Android 原厂 boot。
3. efisp 路线失败：恢复原厂 efisp；同一次诊断不要修改 `boot_a`。
4. QEMU 的 GICR 失败不能作为写机授权。
5. GPT 或基础 extent 不匹配时，Firehose 写入前必须停止。

当前状态见 [TASKS-AND-ISSUES.zh-CN.md](TASKS-AND-ISSUES.zh-CN.md)，完整真机
证据见 [PROVEN-ROUTE-2026-11-23.md](PROVEN-ROUTE-2026-11-23.md)。
