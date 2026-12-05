# 2026-12-05 WSL2 恢复、原始 IPSW 重建与 QEMU 闸门

本文记录 NX741J 路线 A 在 2026-12-05 的本地环境恢复、从原始 IPSW
重建、静态校验和 QEMU 入口验证。它不把新构建候选冒充已经上机验收的旧镜像。

## 结论

- WSL2 已实际启动，`wsl -d Ubuntu -- /bin/true` 返回 0。
- `scripts/check-wsl-env.sh` 返回 PASS，16 vCPU、约 20 GiB 内存和全部
  build/QEMU 工具可见。
- Route A 处于活动状态，Git 中的 board、defconfig 和 XNU series 一致。
- 新 base root 从原始 20H392 IPSW 生成，`golden_image_used=false`。
- patched root、SWEETXNU payload 和 boot 镜像通过静态闸门。
- QEMU 已进入 XNU，并按模型边界停在预期的 GICR panic。
- 真机 GPU 修复后的可见锁屏截图仍是唯一未完成的路线 A 运行验收项。

## 主机环境

| 项 | 当前值 |
|---|---|
| CPU | AMD Ryzen 9 5950X，16 cores / 32 logical processors |
| 物理内存 | 34,265,137,152 B，约 31.9 GiB |
| WSL | Ubuntu 2，16 vCPU |
| WSL 内存/交换 | 20 GB / 8 GB |
| 虚拟化固件 | `VirtualizationFirmwareEnabled=True` |
| Hyper-V | `HypervisorPresent=True` |
| HNS / vmcompute | 均为 Running |
| E 盘 | 本轮发布后约 274.79 GiB 可用 |

`VMMonitorModeExtensions=False` 和
`SecondLevelAddressTranslationExtensions=False` 不能再解释为固件关闭。
当前 Hyper-V 已经接管虚拟化，WMI 的这两个 CPU 标志会被隐藏。真正的判据是
WSL2 能启动、`vmcompute`/`hns` 运行，以及仓库环境脚本 PASS。

## 原始输入

| 输入 | SHA-256 |
|---|---|
| 原始 20H392 IPSW | `ece1194f7e233e9109c5790a8d23a4564a10a254e15ec5b09978a343265568fb` |
| live FDT | `a5c109c0ca6fb30ebe34b915ea090ea4494fe000aadda92042c8575d5b2a8292` |
| D22AP ADT | `9e670987c80493bd69aba7be62e3179c04663324d9249b0973675baac175dbf1` |
| 固定 extent 表 | `2610b3d7a9ebbc1e6ff5adfe09445fa89db67918560e47654c7b4e127daf9544` |

根卷流程为：

```text
原始 IPSW 的三个 APFS image
  -> ios-fuxi/tools/mkiosroot.sh
  -> fuxi-stage-root.py
  -> sweet-root-tweaks.py
  -> NX741J bring-up + proven GPU bundle + iosfw.img
  -> root delta
  -> E: 发布
```

`iosroot-GOLDEN.img` 没有参与输入、修改或发布。

## 本轮产物

| 产物 | SHA-256 | 说明 |
|---|---|---|
| base root | `b2eaefb9f80937bdabdaa9ac3374817de3a47a2a2d4142137d6e9024a9a70307` | 原始 IPSW 重建，尚未加 NX741J bring-up |
| patched root | `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4` | 本地写入并回读哈希一致 |
| payload | `78190204a5625ce3fe5f8489964fc1da29bf6b56226132721f9bc24daf36e5c4` | 静态闸门 PASS |
| boot image | `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c` | Android boot v4，无 ramdisk |
| ADT | `238f3158e6f0e8cc41f57e953f51436c456deaf5403fb0b2a91e85462147900a` | 39 root extents + 1 firmware extent |
| QEMU framebuffer | `7e4971314a35d5a6485b4ac7b6e906d2fc8baab4e07121636999c2455f57b620` | 预期 GICR panic 文本 |
| QEMU registers | `55d77dcfb9ea8fd9ec17b0fc25a218b8d9798d8ca3a2b767594899ee751a4828` | CPU0 停止状态 |

根差异为 18 个连续区段、5,568 个块、22,806,528 B。QEMU 部分区段数量与旧
真机写入报告不同，是因为本轮从原始 IPSW 完整重建成新的候选根卷；旧真机写入
报告和旧 boot SHA 仍作为独立历史证据保留。

主要本地路径：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\
  iosroot-NX741J-20H392-base-20261205.img
  iosroot-NX741J-20H392-proven-20261205.img
  iosroot-NX741J-20H392-20261205-013817.json

E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\rebuild-20261205\
  boot-check.json
  root-delta.json
  loader-boot.img
  payload.img
  qemu-loader\
```

以下小型证据已复制到仓库，避免 `out/` 清理后丢失：

- [boot-check.json](logs/2026-12-05-boot-check.json)
- [root-delta.json](logs/2026-12-05-root-delta.json)
- [QEMU framebuffer text](logs/2026-12-05-qemu-fb.txt)
- [QEMU framebuffer image](logs/2026-12-05-qemu-fb.png)
- [QEMU registers](logs/2026-12-05-qemu-regs.txt)
- [QEMU exception log](logs/2026-12-05-qemu.log)

## 本轮修复

1. `build-proven-route.sh` 将可写 HFSX 工作卷和最终发布路径分开：
   `ROOT_STAGE` 默认位于 `/var/tmp`，所有校验通过后才写入 E 的 `ROOT`。
2. 修复 WSL 上 `mount -o loop,rw,force` 将 loop 降级为只读的问题；
   使用已经验证的 `mount -o loop,force`，并在挂载后检查实际为 `rw`。
3. 为 HFSX mount 增加 EXIT trap，失败时不会遗留挂载。
4. extent 扫描不再用 `awk exit` 提前关闭 `fls` 管道，避免 `pipefail` 的
   SIGPIPE 141。
5. 扫描结果改为 `iosfw:<inode>`，与 `hfs-inode-ranges.py` 当前 API 一致。
6. `run-proven-loader-qemu.sh` 允许独立设置 `EVIDENCE` 和 `WORK`，避免覆盖
   旧成功证据，并拒绝过宽的递归删除目标。

## QEMU 结果

运行命令：

```sh
sudo env \
  BOOT_OUT=/mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/out/proven-route/rebuild-20261205/build \
  EVIDENCE=/mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/out/proven-route/rebuild-20261205/qemu-loader \
  WORK=/var/tmp/proven-loader-qemu-20261205 \
  ./scripts/run-proven-loader-qemu.sh 90
```

预期且实际出现的边界：

```text
SWEET GIC: virtual timer INTID 27
panic: find_gicr_pe_base: cannot find GICR base for core 0 @pe_fiq.c:89
```

`qemu_loader.py` 需要覆盖真机的 `0x8c0000000` 内核 RAM 和
`0xfc800000` framebuffer，因此使用 47 GiB 虚拟 RAM 和 overcommit；这与
完整 UEFI fixture 的 `16G + 8C/16T` 是不同测试，不能混为一个参数。

## 当前边界

| 项目 | 状态 |
|---|---|
| WSL2 build/QEMU 环境 | 完成 |
| 原始 IPSW 重建 | 完成 |
| Route A 静态闸门 | 完成 |
| Loader/XNU QEMU 入口 | 完成，停在模型边界 |
| 真机 Android 恢复证据 | 保留 |
| GPU 修复后的可见锁屏 | 待办 |
| Route B / Mu | 用户暂停 |
| 第 7 步、持久 Data、性能 | 冻结 |

手机当前状态仍是未知；最后确认的设备状态是恢复 Android。下一次真机动作必须
等待用户把手机置于 fastboot，并且只能使用 `fastboot boot`，不能刷写 boot 分区。

## English summary

WSL2 is operational with 16 vCPUs and about 20 GiB RAM. The route-A root,
payload, and boot image were rebuilt from the pinned original IPSW rather than
`iosroot-GOLDEN.img`; the static gate passed. QEMU reached XNU and stopped at
the expected missing-`GICR` model boundary. The only remaining runtime
acceptance item is a visible post-GPU lock screen on the real phone.
