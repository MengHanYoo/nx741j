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

按未冻结阶段估算，当前工程覆盖度约为 **92%**。92% 是按剩余工作量的加权估算
（内核、驱动与根卷为主干，NX-021 首启验收与 NX-016 温控/性能收尾构成剩余部分），
**不是阶段表七个阶段的等权平均值**；若按阶段表等权计算约为 97.9%，两种口径不能
互相推算。该数字只表示工程覆盖度，不表示所有硬件功能都已可用。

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
| NX-019 | 恢复 WSL2，并从原始 IPSW 重建 Route A | 完成，真机待验证 | `docs/WSL2-REBUILD-QEMU-2026-12-05.md`；重建 boot SHA-256 `797e894d2931dfa14bf346d435a9acd6a2f10aabc5c6f03028add24e6927593c`，目前只过静态与 QEMU 闸门 | 12-05 重建 boot 尚未在真机启动；真机已验证的仍是 11-23 的 `1417864756da79f2…`。结案需用 RAM-only `fastboot boot` 启动重建镜像并留存报告 |
| NX-020 | 修复 `vfs_mountroot -> calling setconf` 无限等待 | 完成 | 已证明 mountroot 被清零；11 月后启动快照 `/sbin/launchd` 全零导致新 panic `ENOEXEC`；正确候选 `ec2afaeb…` 的 39/39 段写机回读一致，真机越过进程 1 panic，报告 `out/proven-route/root-extent-write-20261205-121828/report.json` | 无 |
| NX-021 | 恢复 32 个 staged 内置应用 | 第四版已写机但日志证明迁移未执行；gated2 静态校验通过，待写机 | 第四版 `iosroot-NX741J-20H392-migration-gated-20261205.img`，SHA-256 `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61`，已通过 39 个固定 extent 写入。报告 `out/proven-route/root-extent-write-20261205-142422/report.json` 记录 `status=verified`、39 段、HFSX 签名 `HX` 和复位请求；报告 SHA-256 `BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561`。修复保留与当前系统一致的 20H392 build state，使 `MIIsBuildUpgrade=false` 后真正检查迁移 sentinel，同时删除可重建的 LaunchServices/IconState 状态。这些证据只证明写入正确，不证明迁移完成。2026-12-06 回读 `postboot-correct-hfs-20261205-125339.img` 证实该次启动走了 erase-install 分支（`MIIsBuildUpgrade: Did not find last build info`），`Bundle/Application` 缺失、csstore 为 0、`IconState.plist` 仅 1,536 B，即迁移与 LaunchServices 建库均未完成。第五版 `iosroot-NX741J-20H392-gated2-20261206.img`（SHA-256 `068fd3bf2a35aaaf04c4b8d09254f031c5e3c7f81ddcb60b328f3a7d43d3679e`）以 proven 为基座保留 GPU 资源并叠加迁移门控，已过 fsck 与 `verify-proven-root.sh`；2026-12-06 00:56–01:05 已通过 39 个固定 extent 写入并逐段校验（38 段运行内一致，extent-38 单独回读 sha256 `077a7bc2…f36b8` 一致），报告 `out/proven-route/root-extent-write-20261206-005636/report.json`，01:05 复位进入首启。首启于 01:25 到达桌面，01:27 回读（镜像 SHA-256 `eb7dbf54…1a406b5d`）：sentinel 被消费、`RoleUserMigration.plist` 记录 20H392、LaunchServices 生成 2 个 csstore、`IconState.plist` 3,032 B；但 `/Applications` 仍 143 个（未新增）、`staged_system_apps` 被清空、只剩 AppPlaceholders 占位，且 `datamigrator` 在 `00LaunchServicesMigrator` 插件上两次被告警挂死（2 分钟/10 分钟，erase 模式）。结论：建库成功、应用安装未完成。随后改用方案 C（第六版 gated3，SHA-256 `0f6c817e…241f7f4`）：把 32 个 staged bundle 直接 mv 进 `/Applications`、删 IconState、删 sentinel；2026-12-06 01:47 写入并首启，02:23 回读（`postboot-gated3-20261206.img`，SHA-256 `dbd51157…1fde184`）确认 `/Applications` 175 个、IconState 3,668 B/50 个标识、Data 容器 156、无迁移删除，32 个内置应用全部落地。 | 首启预留 20–35 分钟，至少 40 分钟后才判定失败；随后回读 39 段，审计 sentinel 是否被消费、至少 32 个应用安装结果、`mobile_installation.log`、重建的 LaunchServices csstore、`IconState.plist` 与启动行为。不得修改 `boot_a`、efisp 或 GPT。 |
| NX-022 | 提升 9008 与 Android ADB 根镜像传输速度 | 代码完成，真机测速待做 | `scripts/host/write-iosroot-extents-9008.ps1` 新增严格 `TargetSha` 校验，安全默认仍为 `UsbReadback`；`scripts/write-iosroot-device.ps1` 改为暂存 `adb push` + 8 线程 `pinfile rawimport`；`scripts/read-iosroot-device.ps1` 支持 stream/pull 回读并强制整镜像 SHA-256。离线复制/哈希与 PowerShell 解析门禁已通过，详见 `docs/DEVICE-TRANSFER-PERFORMANCE.zh-CN.md`。 | 9008 真机完整跑过 39 段 `TargetSha` 后才能改默认；Android 恢复后再复测 ADB。历史同机速率约为 push 303 MB/s、8 线程导入 1,440 MB/s，不能冒充本轮新测量。 |
| NX-023 | 建立 DeepSeek Harness 自包含交接归档 | 完成 | `docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md`、英文版、`docs/DEEPSEEK-HARNESS-2026-12-05.index.json` 及自动生成的文档/脚本清单 | 每次任务状态变化后与任务总账同步；大型镜像、IPSW 和完整报告继续留在 Git 外，只记录绝对路径与 SHA-256 |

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
| 第四版写机能否证明 32 个 staged 应用已恢复？ | 不能。它只证明 39/39 固定 extent 写入与回读校验、HFSX 签名和复位请求。首启迁移、LaunchServices 建库与应用启动仍需设备回读。 |
| 首启等待多久才能判定迁移失败？ | 已有数据库时历史约 2–5 分钟进入锁屏；从零重建约 15–19 分钟。应用迁移、容器创建与数据库重建建议预留 20–35 分钟，40 分钟前不应判定失败。 |
| `TargetSha` 现在是否已改为 9008 默认校验？ | 没有。功能与离线门禁已完成，但真机尚未完整跑完 39 段，因此 `UsbReadback` 必须继续作为默认值。 |
| staged 应用可执行文件的信任链是否成立？ | 已完成的审计中，32 个主可执行文件全部命中实际 payload trust cache。若未来日志出现 `NOT in the trust cache`，应修复信任链，不应启用 `SystemAppMigratorIgnoreAppsNotInTrustCache` 静默绕过。 |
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
| 2026-12-05 迁移门控根镜像 | `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61` |
| 2026-12-05 第四版写机报告 | `BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561` |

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
- [DEVICE-TRANSFER-PERFORMANCE.zh-CN.md](DEVICE-TRANSFER-PERFORMANCE.zh-CN.md) —
  9008 与 ADB 高速传输路径、安全门禁和仍需完成的真机测速。
- [DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md](DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md) —
  自包含续作说明、命令、证据、存疑项和硬约束。

### NX-022 Android 恢复（2026-12-06 03:09）

实验终止后按 AGENTS 的"成对重建"规则恢复 Android：

```text
boot_a      原厂镜像 backup\ZTEToolBoxParBak_2026.11.09_14.05.38.363\images\boot_a.img
            sha256 3d988255d51fdaf7…，9008 写入 24576 扇区 + 回读 verify match
metadata    fastboot format:f2fs metadata  → format successful
userdata    fastboot format:f2fs userdata  → 89 KB 镜像写入 OKAY
重启        fastboot reboot OKAY
```

iOS 根（39 段 userdata extent）已随 userdata 格式化清除；`super`、`vbmeta`、GPT 全程未改动。
后续若继续 iOS 实验，需要重新 pin 根并重做 9008 写入。
### NX-023 iOS 根改放 userdata 尾部（2026-12-06）

旧布局把 39 段 extent 写在 userdata 开头（绝对 LBA 5,743,400 起，约 16.3 GB），
覆盖 f2fs 元数据区，导致写回原厂 `boot_a` 后 Android 无法挂 `/data`、只能进 recovery。

新方案：根作为**一段连续 extent**放到 userdata 尾部（尾部再留 8 GiB 余量）。

```text
userdata         LBA 4,875,048..248,838,138 (930.6 GiB)
root placement   LBA 242,546,683..246,740,986 (part_off 973,503,016,960)
head for /data   906.6 GiB
```

- 工具：`scripts/host/plan-iosroot-tail-placement.ps1`（输出 pinfile JSON，带 `-DryRun`）；
- 写入：`write-iosroot-extents-9008.ps1` + 新 JSON（首次空白目标加 `-AllowBlankTarget`）；
- 必须同步重建 payload/boot_a（ADT 的 root extents 变了）；
- 未解决：恢复出厂仍会清尾部；Android 写满后可能分配到尾部（见
  `docs/LAYOUT-TAIL-PLACEMENT-2026-12-06.md` 第四节）。

**验证结果（2026-12-06 15:04）**：尾部布局已实机闭环——写尾部根 → iOS 桌面 → 原厂 `boot_a`
→ Android 桌面（`/data` 4.8G）→ Android 格式化 data 后尾部根仍 `HX` → iOS 再启动 → 原厂
`boot_a` 再启动 Android（`/data` 5.6G，未被重建）。切换系统只需换 `boot_a`，不再格式化。

### NX-024 A 批离线项完成（2026-12-06 16:10）

- A1 日志：`scripts/host/nxlog-fixture.py`、`read-route-log.py --log-region`、ADT
  `pandora-log-extents`（build-payload 支持 `LOG_EXTENTS`）、组件启动记录 + panic 刷盘
  （xnu 补丁 `0023-nx741j-log-flush.patch` + `patches/components/0001-sheng-ufs-wait.patch`）；
- A2：`native-ufs-wait`/`native-ufs-spin-us` 节拍 + `native-ufs-probe=14` 只读基准（QD1）；
- A3：`mkadt_nx741j.py --smmu` 描述节点 + `docs/DMA-OWNERSHIP-2026-12-06.md`；
- A4：`package.sh` verify 增命令行 1000 B 闸与 `patches` 清单；6 场景 smoke 证据归档
  `out/qemu/smoke-20261206/`。
编译验证：kernel.macho `bf21f269…`（0023 已应用、0 error）。真机证据待 B 批。
