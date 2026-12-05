# NX741J 任务、问题与证据总账

更新时间：2026-12-05（Asia/Shanghai）

本文是仓库当前权威的任务清单。旧 handoff 和探针记录继续作为历史证据保留，
其中仍未完成的项目已统一归类到这里。

当前工作区、未提交改动和 DeepSeek Harness 恢复顺序另见
[HANDOFF-2026-12-03.md](HANDOFF-2026-12-03.md)。
2026-12-05 的 WSL2、原始 IPSW 重建和 QEMU 证据见
[WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md)。
内置应用与 Home Screen 修复见
[APP-MIGRATION-2026-12-05.zh-CN.md](APP-MIGRATION-2026-12-05.zh-CN.md)。

状态定义：

- **完成**：源码、产物和验证证据都存在。
- **待办**：仍可推进，但尚未达到验收条件。
- **阻塞**：已有可复现的外部条件或架构阻塞。
- **冻结**：用户明确决定暂缓。
- **已被取代**：仅保留历史价值，不在当前主线中。

## 总体结论

- 最后一次确认的 Android 状态正常：`sys.boot_completed=1`、slot `_a`、
  Android 17 `CP2A.260605.016`。
- iOS 的 `ABL -> boot_a` 用户态路线已经成立。从实际 HFSX 读回的日志证明
  `launchd`、`SpringBoard`、`backboardd`、`lsd` 与 DataMigration 均运行过。
- WSL2 已恢复，16 vCPU、约 20 GiB RAM 和完整 build/QEMU 工具链通过环境闸门；
  2026-12-05 又从原始 IPSW 重建并通过 Route A 静态/QEMU 闸门。
- 之前只显示 Apple logo 的原因已经定位：缺少 `NativeAdrenoMetal` 插件、
  缺少 `iosfw.img`，并且启动参数未带 GPU 选项。旧锁屏版本插件和 GPU 固件
  extent 已通过一次逐区校验的 9008 写入补齐。
- 用户已确认真机进入 iOS，成功路线不再受 GPU 可见性阻断。当前运行验收转到
  NX-021 的内置应用迁移。
- `efisp -> rawdump -> Mu UEFI -> DarwinBoot` 是另一条诊断路线，当前仍阻塞在 Mu，
  不是已安装的 iOS 路线。
- 第 7 步冻结；持久 Data 与性能工作也冻结，等能看见 iOS 系统后再做。

## 整体进度

| 官方阶段 | 覆盖度 | 已验证边界 |
|---|---:|---|
| 1. 输入与构建树 | 100% | 原始 iPhone X 20H392 IPSW；本地源码和工具链固定 |
| 2. 共享支持与 OS ABI | 100% | iOS 16.7.16/20H392 profile |
| 3. 设备仓库与固件数据 | 100% | NX741J 板级、ADT、GPT、extent 与固件资源 |
| 4. 构建、payload、启动镜像 | 100% | 仓库内 `proven-loader` 可构建 |
| 5. 内核与硬件描述 | 100% | 真机已证明 Loader -> SWEETXNU -> XNU -> HFSX |
| 6. 驱动适配 | 约 90% | 存储/显示/HID/CPU 已集成；可见 GPU 结果与最终温控/性能策略仍待完成 |
| 7. USB/Wi-Fi/音频/基带/相机/背屏 | 冻结 | 不纳入当前百分比 |
| 8. 记录、启动与恢复 | 约 95% | 源码、哈希、报告与清理记录已整合；截图仅作为可选证据 |

按未冻结阶段估算，当前工程覆盖度约为 **92%**。该数字只表示工程覆盖度，
不表示所有硬件功能都已可用。

## 当前任务

| ID | 任务 | 状态 | 证据 | 剩余动作 |
|---|---|---|---|---|
| NX-001 | iOS 实验后恢复 Android | 完成 | `out/proven-route/device-write-20261123-004523/write-report.json`；boot SHA-256 `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` | 无 |
| NX-002 | 恢复原厂 efisp | 完成 | SHA-256 `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` | 无 |
| NX-003 | 从原始 IPSW 构建 HFSX 根卷与固定 extent | 完成 | 39 extents，4,194,304 blocks，DMA 低于 36 bit | 无 |
| NX-004 | 将已验证 loader 源码并入本仓库 | 完成 | `proven-loader/`、`scripts/build-proven-route.sh` | 清理后保持可构建 |
| NX-005 | RAM-only `fastboot boot` 路线 | 完成 | `scripts/host/fastboot-boot-proven.ps1`；无 flash/erase 命令 | 设备需枚举为 fastboot |
| NX-006 | 启动镜像/根卷/extent 静态闸门 | 完成 | `out/proven-route/boot-check-gpu.json` | 修改启动参数或 extent 后重跑 |
| NX-007 | Loader/XNU 的 QEMU 入口闸门 | 完成，但受模型限制 | `out/proven-route/rebuild-20261205/qemu-loader/`；QEMU 已进入 XNU，并在预期 GICR 处停止 | QEMU `virt` 不提供真实 GICR |
| NX-008 | 真机首次挂载 HFSX | 完成 | 挂载计数增加；文件数 `184164 -> 185376` | 无 |
| NX-009 | launchd 与核心用户态 | 完成 | SpringBoard、backboardd、lsd、DataMigration 日志 | 无 |
| NX-010 | 恢复 GPU 用户态组件 | 完成 | 插件 SHA-256 `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` | 无 |
| NX-011 | GPU 修复后的可见锁屏 | 完成 | 用户已确认真机进入 iOS；GPU 不再阻断可见系统。应用完整性问题转入 NX-021 | 仅可选补存截图 |
| NX-012 | 独立 efisp/Mu 路线 | 阻塞（回归；用户暂停，不投入） | `SmemStubDxe: no handles to connect`、`msbootpolicy.efi`、`Image not found` | 先修 Mu 句柄/协议问题，禁止与 `boot_a` 混测 |
| NX-013 | 真实 ADT 的 QEMU smoke | 阻塞/暂缓 | QEMU 不模拟 `GICR@0x17080000`；预期 `find_gicr_pe_base` panic | 用户已要求暂不修 |
| NX-014 | USB/Wi-Fi/音频/基带/相机/背屏 | 冻结 | 用户决定 | 看见 iOS 系统后再恢复 |
| NX-015 | 持久 Data 与性能 | 冻结 | 用户决定 | 看见 iOS 系统后再恢复 |
| NX-016 | 温控、持续 GPU、相机和电池策略 | 待办/暂缓 | 硬件专用实现尚未闭环 | 需要真机运行数据 |
| NX-017 | 清理失败启动、payload、QEMU 与刷写残留 | 完成 | `docs/CLEANUP-2026-12-01.md` | 无 |
| NX-018 | 两条路线的 board/config/XNU series 整合 | 完成 | `configs/routes/route-a/`、`configs/routes/route-b/`、`scripts/switch-route.sh` | 构建后切回路线 A 再提交无关代码 |
| NX-019 | 恢复 WSL2，并从原始 IPSW 重建 Route A | 完成 | `docs/WSL2-REBUILD-QEMU-2026-12-05.md`；boot SHA-256 `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c` | 后续真机运行已证明 |
| NX-020 | 修复 `vfs_mountroot -> calling setconf` 无限等待 | 完成 | 已证明 mountroot 被清零；11 月后启动快照 `/sbin/launchd` 全零导致新 panic `ENOEXEC`；正确候选 `ec2afaeb…` 的 39/39 段写机回读一致，真机越过进程 1 panic，报告 `out/proven-route/root-extent-write-20261205-121828/report.json` | 无 |
| NX-021 | 恢复 32 个 staged 内置应用 | 已写入，待外观验收 | 根卷有两个 Application 容器目录缺失，`RoleUserMigration.plist` 又使迁移被标记为完成；IconState 只有 6 个应用。候选 `5c824af192420c87d1c1c2b88a61c98e18fccd0061a1188c79ec652fd9160cde` 已写 39/39 段并全部回读一致，设备已复位。详见 `docs/APP-MIGRATION-2026-12-05.zh-CN.md` | 确认新增图标出现并可启动；若未出现则只读回读迁移日志 |

## 已知问题与约束

### 两条启动路线必须隔离

1. 已验证的开发路线是
   `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0`。
2. data-a-live 兼容的开发操作是 RAM-only
   `fastboot boot loader-boot.img`。
3. RAM-only 流程不得写、擦除或 `flashall` boot 分区。
4. 诊断路线是
   `efisp -> rawdump -> Mu UEFI -> UniXNUDxe -> DarwinBoot`。
5. 诊断 `boot_a` 时不要保留自研 P7 efisp；诊断 Mu 时不要同时修改 `boot_a`。
6. 切换完整配置使用 `scripts/switch-route.sh route-a|route-b`，不要只手改
   `board.toml`。

### Mu 路线

Mu 的故障发生在 DarwinBoot 之前：

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

真实观测是句柄数为 0，因此需要修协议枚举或 Mu 平台初始化，不能靠继续
随机替换 boot 镜像解决。

### QEMU 模型

Loader QEMU 测试能验证 loader、payload、ADT、trust cache 与 XNU 入口，
不模拟 NX741J 的 UFS、GIC、显示、触摸或 PMGR。预期停止点为：

```text
SWEET GIC: virtual timer INTID 27
panic: find_gicr_pe_base: cannot find GICR base for core 0 @pe_fiq.c:89
```

这是模型边界，不是新的 NX741J 启动回归。

### 当前主机

主机是 AMD Ryzen 9 5950X，Windows 可见 16 cores / 32 logical processors。
WSL 通过 `.wslconfig` 固定为 16 vCPU、20 GB RAM、8 GB swap，给 Windows
保留其余 CPU 和约 12 GiB 内存。当前 WSL2 已正常启动，
`vmcompute` 与 `hns` 均在运行，`scripts/check-wsl-env.sh` 返回 PASS。

当前只读检查：

```text
HypervisorPresent=True
VirtualizationFirmwareEnabled=True
NumberOfCores=16
NumberOfLogicalProcessors=32
```

Hyper-V 已接管虚拟化时，WMI 中的 `VMMonitorModeExtensions` 和
`SecondLevelAddressTranslationExtensions` 可显示为 false；这不再是固件关闭的
证据。实际验收以 WSL2 启动、服务状态和环境脚本 PASS 为准。

## 存疑问题与假设

| 问题 | 当前结论 |
|---|---|
| 手机现在是否正在运行 iOS？ | 用户已确认出现可见 iOS；随后写入应用迁移修复并复位。后续运行状态应以新的设备回读为准。 |
| 已证明 launchd/SpringBoard 运行吗？ | 已证明，证据来自实际 HFSX 日志。 |
| 这能证明锁屏已显示吗？ | 用户已确认真机进入 iOS；日志证明用户态执行，截图仅作为可选留档。 |
| `iosroot-GOLDEN.img` 是构建输入吗？ | 不是。主线从原始 IPSW 根卷构建。 |
| `boot_a` 与 efisp 路线能混用吗？ | 不能。两条入口的故障域和恢复方式不同。 |
| QEMU 的 GICR panic 是产品回归吗？ | 不是。QEMU `virt` 没有真实 ADT 中的物理 GICR 地址。 |
| 失败的 9008 raw 读取可以删除吗？ | 临时 `flash-work` 已删除；成功哈希、报告和最小证据保留。 |
| route-B profile 与 11-22 原始 board 相同吗？ | 不同。profile 保留后续的固定 root LBA、`native-ufs-noverify=1` 和 Mu 锁补丁；原始快照另存于 `docs/route-b/`。 |

## 成功产物哈希

| 产物 | SHA-256 |
|---|---|
| 2026-11-22 原始 IPSW 根卷 | `7fd949bb026ef84d22bf316f28c41234358e41c65e4f393e1a3d1ffe1731b6ea` |
| 2026-11-22 首次修补根卷 | `dd7dee484eee2faf03484f5c9726682ed562fe7163dd3a362d167454df280ac4` |
| 2026-11-22 GPU 目标根卷 | `dc0a1d9fb4c7eefe1c8a36d7e1a2684a86d7d8f402340a08e98f2a88436e51b1` |
| 2026-11-23 真机已验证 payload | `e701e8a04b2db0786813f5b5daf734b0790dede279e932f5c76baee30542629e` |
| 2026-11-23 真机已验证 `boot_a` | `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398` |
| Metal 插件 | `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` |
| 原厂 efisp | `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` |
| 恢复 Android 的 `boot_a` | `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` |
| 2026-12-05 新 base root（原始 IPSW） | `b2eaefb9f80937bdabdaa9ac3374817de3a47a2a2d4142137d6e9024a9a70307` |
| 2026-12-05 新 patched root 候选 | `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4` |
| 2026-12-05 新 payload 候选 | `78190204a5625ce3fe5f8489964fc1da29bf6b56226132721f9bc24daf36e5c4` |
| 2026-12-05 新 boot 候选 | `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c` |

## 证据与操作文档

- [BOOT-ROUTES.zh-CN.md](BOOT-ROUTES.zh-CN.md) — 两条启动路线的完整步骤。
- [ROUTES-CONSOLIDATED-2026-12-04.md](ROUTES-CONSOLIDATED-2026-12-04.md) — 两条路线的状态、证据与回归边界。
- [ROUTE-B-CONTINUE-2026-12-04.md](ROUTE-B-CONTINUE-2026-12-04.md) — 路线 B 暂停后的恢复步骤。
- [PROVEN-ROUTE-2026-11-23.md](PROVEN-ROUTE-2026-11-23.md) — 根卷、payload、
  GPU 与 9008 写入证据。
- [POSTBOOT-LOG-2026-11-23.md](POSTBOOT-LOG-2026-11-23.md) — HFSX 与用户态日志。
- [CLEANUP-2026-12-01.md](CLEANUP-2026-12-01.md) — 已删除失败产物与保留项。
- [EFISP-ROUTE-ANALYSIS.md](EFISP-ROUTE-ANALYSIS.md) — efisp 约束与回滚。
- [QEMU-MODEL.md](QEMU-MODEL.md) — QEMU 能验证和不能验证的边界。
- [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md) —
  本轮 WSL2 环境、原始 IPSW 重建、修复项和 QEMU 证据。
- [APP-MIGRATION-2026-12-05.zh-CN.md](APP-MIGRATION-2026-12-05.zh-CN.md) —
  内置应用缺失的根因、修复、39 段写机报告与验收边界。
