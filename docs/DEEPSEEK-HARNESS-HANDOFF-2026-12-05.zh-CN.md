# DeepSeek Harness 续作交接：NX741J（2026-12-05）

本文把 NX741J iOS 移植当前的主线、已完成项、未完成项、存疑问题、失败边界、
脚本入口、证据哈希和恢复命令收束到一个可直接继续操作的快照。任务是“归档并
交接”，不是重新从 UFS bring-up 开始猜步骤。

## 先读什么

续作时按以下顺序读取：

1. 本文。
2. [TASKS-AND-ISSUES.zh-CN.md](TASKS-AND-ISSUES.zh-CN.md)：权威任务总账。
3. [APP-MIGRATION-2026-12-05.zh-CN.md](APP-MIGRATION-2026-12-05.zh-CN.md)：
   32 个 staged app 迁移的根因、四版修改和写入证据。
4. [BOOT-ROUTES.zh-CN.md](BOOT-ROUTES.zh-CN.md)：Route A 与 Route B 的完整步骤。
5. [WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md)：
   WSL、原始 IPSW 重建和 QEMU 门禁。
6. [DEVICE-TRANSFER-PERFORMANCE.zh-CN.md](DEVICE-TRANSFER-PERFORMANCE.zh-CN.md)：
   9008/ADB 高速传输。
7. [DEEPSEEK-HARNESS-2026-12-05.index.json](DEEPSEEK-HARNESS-2026-12-05.index.json)：
   机读状态与关键路径。
8. [ARCHIVE-INDEX-2026-12-05.zh-CN.md](ARCHIVE-INDEX-2026-12-05.zh-CN.md)：
   所有文档和脚本的路径、大小与 SHA-256。

## 当前结论

- 已验证主线是
  `ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0`。
- 真机已经进入过可见 iOS；`launchd`、`SpringBoard`、`backboardd`、`lsd` 和
  DataMigration 均在实际 HFSX 日志中出现。
- 桌面最初只有相册、App Store、电话、短信、Safari 和设置，根因不是应用内容
  缺失，而是 32 个 `private/var/staged_system_apps` 没有完成首启系统应用迁移。
- 第四版根镜像已通过固定 39 个 `userdata` extent 写入。报告记录 39 段、
  `status=verified`、HFSX 签名 `HX`、复位请求；39 个 program 与 39 个 verify
  错误流共 78 个，连同 configure、signature、reset、sahara 共 82 个 `.err.txt`
  全部为空。
- **这不等于 32 个应用已经恢复。** 设备首启迁移、容器创建、LaunchServices
  重建和 SpringBoard 新 IconState 仍待回读审计，NX-021 仍处于
  “已写机，首启验收待完成”。
- 最后确认的设备事件是写入后复位；当前手机运行状态未知。不要沿用旧桌面现象
  直接判断第四版失败，也不要在没有回读证据时声称迁移成功。
- Route B（Mu/efisp）仍停在 `msbootpolicy.efi / Image not found` 与零句柄问题，
  用户已暂停。第 7 步仍冻结，真实 ADT 的 QEMU smoke 暂不修。

未冻结阶段按任务总账估算工程覆盖约 **92%**。92% 是按剩余工作量的加权估算，**不是**
阶段表七个阶段的等权平均（等权约 97.9%），两种口径不能互相推算。该百分比表示
工程和证据覆盖，不表示所有硬件驱动都已生产可用。

## 当前任务矩阵

### 已完成

| ID | 已完成内容 |
|---|---|
| NX-001 | 实验后恢复 Android，并保留可回滚 `boot_a` 哈希 |
| NX-002 | 恢复原厂 efisp |
| NX-003 | 从原始 IPSW 构建 HFSX 根卷与固定 extent 表 |
| NX-004 | 已验证 loader 源码进入仓库并可构建 |
| NX-005 | data-a-live 兼容的 RAM-only `fastboot boot` |
| NX-006 | boot/root/extent 静态门禁 |
| NX-007 | QEMU 进入 XNU，按模型边界停在 GICR |
| NX-008 | 真机首次挂载 HFSX |
| NX-009 | launchd 与核心用户态执行 |
| NX-010 | 恢复 Metal/GPU 固件组件 |
| NX-011 | 用户确认真机出现可见 iOS |
| NX-017 | 清理旧失败启动与临时构建 |
| NX-018 | Route A/B 配置整体切换 |
| NX-020 | 修复 `vfs_mountroot -> calling setconf` 无限等待 |
| NX-023 | 建立本文档、JSON 和完整文件索引 |

### 当前未完成

| ID | 状态 | 剩余工作 |
|---|---|---|
| NX-021 | 已写机，首启迁移待验收 | 回读 39 段并审计 sentinel、32+ app 安装、容器、日志、csstore、IconState 和启动行为 |
| NX-022 | 代码完成，真机测速待做 | 9008 39 段 `TargetSha` 真机验证；Android 恢复后复测 ADB 写读 |
| NX-019 | 重建完成，真机待验证 | 12-05 重建 boot `797e894d…` 只过静态与 QEMU 闸门；用 RAM-only `fastboot boot` 在真机启动并留存报告，真机已验证的仍是 11-23 的 `1417864756…` |
| NX-016 | 待办/暂缓 | 温控、持续 GPU、相机与电池策略需要真实运行数据 |

### 阻塞或冻结

| ID | 状态 | 边界 |
|---|---|---|
| NX-012 | 阻塞，用户暂停 | Route B 的 Mu 句柄/协议初始化与 `msbootpolicy.efi` |
| NX-013 | 暂缓 | QEMU `virt` 不模拟真实 ADT 的 `GICR@0x17080000`，不要现在修 |
| NX-014 | 冻结 | USB、Wi-Fi、音频、基带、相机、背屏 |
| NX-015 | 冻结 | 持久 Data 与总体性能策略 |

## 两条启动路线

### Route A：已验证主线

```text
ABL -> boot_a Image -> SWEETXNU -> XNU -> HFSX ufsroot0
```

- data-a-live 兼容的开发操作只允许 RAM-only：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\fastboot-boot-proven.ps1
```

- 该脚本明确执行 `fastboot boot`，不写 boot 分区。
- 当前应用迁移问题位于 `private/var`，不应再改 `boot_a`、efisp 或 GPT。
- 对根卷的合法写入面只有固定 39 个 `userdata` extent。

### Route B：诊断支线

```text
efisp P7 -> rawdump -> Mu UEFI -> BDS -> UniXNUDxe -> DarwinBoot
```

- 当前阻塞在 DarwinBoot 之前。
- 真实观察：

```text
SmemStubDxe: no handles to connect
msbootpolicy.efi
Image not found
```

- 不要用继续替换 boot 镜像或随机刷写来“试”。恢复时先修 Mu 的句柄/协议枚举，
  并先移除自研 P7 efisp。
- 切换配置：

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-a
scripts/switch-route.sh route-b
```

任何时刻只处理一条入口，不把 Route B 故障误判为 Route A 回归。

## NX-021 的权威证据

当前镜像：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img
17,179,869,184 bytes
SHA-256 b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61
```

固定 extent 表：

```text
E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json
1,695 bytes
SHA-256 2610b3d7a9ebbc1e6ff5adfe09445fa89db67918560e47654c7b4e127daf9544
```

第四版写机报告：

```text
E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\root-extent-write-20261205-142422\report.json
17,235 bytes
SHA-256 BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561
status=verified
extent_count=39
hfs_signature=HX
reset=true
```

报告目录中 `extent-NN-program.err.txt` 与 `extent-NN-verify.err.txt` 各 39 个（共
78 个），连同 `configure`、`hfs-signature`、`reset`、`sahara` 四个错误流共 82 个
`.err.txt`，全部为 0 字节。

### 根因

反汇编和历史日志一致表明：

```text
MIIsBuildUpgrade == true
  -> System App Migration is complete

MIIsBuildUpgrade == false
  -> 检查 DMIsMigrationNeeded
     true  -> 需要迁移
     false -> 记录当前 build 并标记完成
```

因此只删除 `RoleUserMigration.plist` 不够；删除 `LastBuildInfo.plist` 和
`MigrationInfo.plist` 又会落入 erase-install 分支。第四版保留与 20H392 一致的
build state，同时保留 DataMigration sentinel，并删除可由启动过程重建的
LaunchServices、lsd cache、IconState 和相关错误迁移状态。

### 已证明与未证明

已证明：

- 镜像哈希匹配。
- 39/39 固定 extent 已写入。
- 报告状态为 verified，HFSX 签名为 `HX`。
- 39 个 program 与 39 个 verify 错误流（共 78 个）为空。
- 已请求复位。

尚未证明：

- sentinel 被 datamigrator 消费。
- `Bundle/Application` 至少出现 32 个安装结果。
- 每个应用的数据容器成功创建。
- `mobile_installation.log` 中出现 SystemAppMigrator 安装记录。
- `lsd` 重建 LaunchServices csstore。
- SpringBoard 新建 `IconState.plist`。
- 所有预期图标可见且可启动。

## 首启验收

已有 LaunchServices 数据库时，历史进入锁屏约 2–5 分钟；从零重建曾需约
15–19 分钟。应用迁移、容器创建与数据库重建叠加时，应预留 **20–35 分钟**；
**40 分钟前不要判定失败**。缺少图标但仍在迁移中，不能直接进入下一轮改写。

手机进入 9008 后，先做只读回读：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\scripts\host\read-iosroot-extents-9008.ps1 `
  -ExtentsJson E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json
```

然后审计回读镜像：

```powershell
wsl.exe -u root bash /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/audit-firstboot-migration.sh `
  /mnt/e/default-workspace/z80u-collect/READBACK_IMAGE.img
```

必须检查：

```text
private/var/datamigrator/migrate                  已消费或删除
private/var/containers/Bundle/Application         至少 32 个安装结果
private/var/mobile/Containers/Data/Application    新容器或迁移后的容器
mobile_installation.log                           SystemAppMigrator 安装记录
RoleUserMigration.plist                           重新生成
LaunchServices csstore                            由 lsd 新建
IconState.plist                                   由 SpringBoard 新建
```

32 个 staged app 的主可执行文件已全部命中实际 payload trust cache。如果回读日志
出现 `NOT in the trust cache`，应修信任链；不要把
`SystemAppMigratorIgnoreAppsNotInTrustCache` 当作静默成功开关。

## WSL、构建和 QEMU

当前主机：

| 项 | 值 |
|---|---|
| CPU | AMD Ryzen 9 5950X，16C/32T |
| Windows 内存 | 约 31.9 GiB |
| WSL | Ubuntu 2 |
| WSL vCPU / RAM / swap | 16 / 20 GB / 8 GB |
| 内核树 | `/opt/work/nx741j-build/UniXNU` |
| UEFI 树 | `/opt/work/uefi-sheng-main` |
| 工具链 | `/opt/unixnu-linux` |
| QEMU fixture | 16 GB RAM，8C/16T |
| 内核构建默认 | 16 jobs |

环境闸门：

```powershell
wsl.exe -d Ubuntu -u root -- bash `
  /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/check-wsl-env.sh
```

预期包含：

```text
kernel_tree=/opt/work/nx741j-build/UniXNU
uefi_tree=/opt/work/uefi-sheng-main
cpu=16
python3=/usr/bin/python3
dtc=/usr/bin/dtc
qemu-system-aarch64=/usr/bin/qemu-system-aarch64
clang=/usr/bin/clang
PASS paths resolve; build is ready for the QEMU gate
```

构建和 loader QEMU 的准确步骤见
[WSL2-REBUILD-QEMU-2026-12-05.md](WSL2-REBUILD-QEMU-2026-12-05.md)。关键边界：

- 从原始 20H392 IPSW 构建，不使用 `iosroot-GOLDEN.img` 作为输入。
- 内核默认 16 jobs；EDK2、package、smoke 可分别覆盖并发。
- loader QEMU 能验证 loader、payload、ADT、trust cache 与 XNU 入口。
- 它不模拟 NX741J 的 UFS、GIC、显示、触摸或 PMGR。
- 预期停止在：

```text
SWEET GIC: virtual timer INTID 27
panic: find_gicr_pe_base: cannot find GICR base for core 0 @pe_fiq.c:89
```

- 这是模型边界，不是新的真机启动回归；用户已要求暂不修 NX-013。

## 9008 和 ADB 传输

### 9008

`scripts/host/write-iosroot-extents-9008.ps1` 有两条路径：

| 模式 | 校验 | 默认 |
|---|---|---|
| `UsbReadback` | 每次从 USB 完整回读区间并比较 | 是 |
| `TargetSha` | 目标端计算摘要，主机比较 32 字节 SHA-256 | 否 |

`TargetSha` 只有同时满足退出码 0、出现目标端计算标记、解析到 64 位摘要且摘要
完全一致才通过。它还没有在真机完整跑过 39 段，因此不得把安全默认改成高速模式。

### Android ADB

写入：

```text
adb push 到设备暂存
  -> pinfile rawimport（默认 8 线程）
  -> 完整 pinfile rawhash
```

读取：

```text
adb exec-out pinfile rawread > 本地 .part
  -> 主机整镜像 SHA-256
  -> 成功后改名为最终文件
```

同机历史实测约为 `adb push 303 MB/s`、8 线程导入 `1,440 MB/s`、16 GiB 总流程
65.4 秒；旧 `exec-in | rawwrite` 只有约 55 MB/s。这些是历史数据，不是本轮新测。
详细参数和脚本命令见
[DEVICE-TRANSFER-PERFORMANCE.zh-CN.md](DEVICE-TRANSFER-PERFORMANCE.zh-CN.md)。

## 产物与回滚边界

| 产物 | SHA-256 |
|---|---|
| 原始 20H392 IPSW | `ece1194f7e233e9109c5790a8d23a4564a10a254e15ec5b09978a343265568fb` |
| 从原始 IPSW 重建 base root | `b2eaefb9f80937bdabdaa9ac3374817de3a47a2a2d4142137d6e9024a9a70307` |
| 已验证 patched root | `ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4` |
| 真机已验证 boot_a | `1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398` |
| Metal 插件 | `04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf` |
| 原厂 efisp | `4df183594a63af28c681e48b1d9fdb0305ee055ea8fde92118a1e0af7a5f6f17` |
| Android 恢复 boot_a | `3d988255d51fdaf7d6ae46fc3a36373d37e88bf52e8b437557d12b0148a90cf7` |
| 第四版迁移门控根镜像 | `b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61` |
| 第四版写机报告 | `BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561` |

大型镜像、IPSW、完整写机报告和构建产物保留在 E 盘，不进入 Git，只通过绝对路径
和 SHA-256 引用。

## 存疑项

1. 第四版首启迁移是否真正完成，必须由新一轮回读决定。
2. 如果缺少图标，究竟是 datamigrator 未消费 sentinel、SystemAppMigrator 安装
   失败、csstore 未重建，还是 SpringBoard 布局未刷新，必须从日志区分。
3. `TargetSha` 是否对该设备上全部 39 段稳定可用，尚无完整真机结果。
4. 新的 ADB 写读速率需要 Android 恢复后重新测量。
5. 当前手机重新进入 9008 是否仍保留第四版的 `private/var` 结果，需要先只读回读。
6. 历史 DeepSeek Harness 曾停在 `NATIVE_UFS: publication done=1 published=2`；
   当前工程已越过 UFS publication 到可见 iOS 和 HFSX 用户态，不能把任务倒退为
   重做 UFS bring-up。
7. 12-05 从原始 IPSW 重建的 boot `797e894d…` 只过静态与 QEMU 闸门，尚未在真机
   启动；真机已验证的仍是 11-23 的 `1417864756…`。NX-019 因此记为“重建完成，
   真机待验证”。

## 工作区与 Git

- 主仓库：
  `E:\default-workspace\z80u-collect\repos\UniXNU-nx741j`
- 分支：`main`
- 快照 HEAD：`f2a282e`
- GitHub 目标：`MengHanYoo/nx741j` 的 `unixnu-nx741j` 分支
- 当前归档轮次没有 commit，因为仓库 `AGENTS.md` 要求用户明确要求后才提交。
- 当前存在此前性能、迁移和审计脚本的未提交改动；接手时先运行
  `git status --short`，保留所有未提交工作，禁止 `git reset --hard` 或
  `git clean`。

## 给 DeepSeek Harness 的直接起始提示

```text
先完整阅读
docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md、
docs/TASKS-AND-ISSUES.zh-CN.md、
docs/APP-MIGRATION-2026-12-05.zh-CN.md
和 docs/DEEPSEEK-HARNESS-2026-12-05.index.json。

当前主线是 Route A 的 NX-021 首启迁移验收，不是重做 UFS、boot_a、efisp、
GPT 或 Route B。保持 Route A 活动配置。手机进入 9008 后，先只读回读 39 个
固定 extent，再用 audit-firstboot-migration.sh 检查 sentinel、Bundle/Application、
Data containers、mobile_installation.log、LaunchServices csstore 和
IconState.plist。首启预留 20–35 分钟，40 分钟前不要判失败。

不得写或擦除 boot 分区，不得混用 Route B，不得启用
SystemAppMigratorIgnoreAppsNotInTrustCache 静默绕过，不得修复暂缓的 QEMU smoke，
不得自动 commit。每一步先给出证据文件和结论，再决定下一步。
```
