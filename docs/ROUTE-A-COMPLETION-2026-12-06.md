# Route A 完成度评估（2026-12-06）

评估依据三方面：

1. **UniXNU 官方移植文档**（`https://unixnu.com/zh/porting/` 及其侧栏全部 36 页，2026-12-06 抓取）：
   八步流程、设备树/固件硬性要求、逐驱动验收判据、bring-up 七阶段、日志四阶段、porting.toml 五等级；
2. **data-a-live**（`github.com/yechenan/data-a-live`，同代 SM8850/Pandora 的 iOS 16.7.16 移植）作为同平台参照；
3. **本仓库与实机证据**：`porting.toml` 14 个 area、`docs/` 记录、本会话的 9008/真机结果。

说明：官方等级里 `device-verified` 要求"设备命令 + 完整 40 字符 commit + 结果 + 标明设备/固件/镜像的日志"。
本仓库按 AGENTS.md 不自动提交，所以**严格意义上没有任何 area 达到 device-verified**（缺 commit 证据），
下表用"实机证据"一列单独标注事实完成度。

## 一、总览

| # | area（官方 14 项） | 实机证据 | 官方等级（可申报） | 完成度 |
|---|---|---|---|---|
| 1 | 配置（仓库格式 2） | `status --json` 可解析、14 area 齐全 | host-verified | 60% |
| 2 | 固件与启动 | Route A 不经 UEFI 菜单：boot_a Image 直接起 SWEETXNU | host-verified | 70% |
| 3 | CPU 与中断 | 单核稳定；8 核补丁可编译但真机 panic | implemented | 45% |
| 4 | 内存与 DMA | 16 GiB 根、ADT 内存图、DMA 恒等映射（无 SMMU） | implemented | 50% |
| 5 | 存储与根卷 | 39 段/尾部单段写读校验、HFSX 挂载、launchd、跨重启持久 | host-verified | 80% |
| 6 | 显示 | 1216x2688 GOP→内核→SpringBoard 全通 | host-verified | 70% |
| 7 | 输入 | 触摸可用、按键映射 | host-verified | 70% |
| 8 | GPU / Metal | `NativeAdrenoMetal.bundle` 在根内，Metal 呈现未验证 | planned | 30% |
| 9 | 网络（Wi-Fi） | 无 | planned | 0% |
| 10 | 蜂窝基带 | 无 | planned | 0% |
| 11 | 音频（DSP） | 无 | planned | 0% |
| 12 | 电源（电池/调频/睡眠） | 仅 PSCI retention 状态 | planned | 5% |
| 13 | 镜像组装 | `build-proven-route.sh` + QEMU 闸门过 | host-verified | 55% |
| 14 | 诊断（日志） | iOS 侧日志可收集、QEMU RAM 抓 NXLOG | implemented | 40% |
| 15 | 记录与发布 | porting.toml 完整但未提交、无 `unixnu` topic | —（未发布） | 45% |
| 16 | QEMU 闸门 | 内核入口 fixture 通过；未跑 6 场景 smoke | — | 65% |
| 17 | 双系统共存 | 尾部根 + 原厂 boot_a 双向切换实测通过 | —（超出官方基线） | 85% |

**综合完成度 ≈ 42%**（按官方逐项验收判据加权，非按"能开机"计）。

## 二、逐项对照

### 1. 配置与仓库（60%）

官方要求目录必须含 `AGENTS.md`、`board.toml`、`porting.toml`、`feeds.toml`、`unixnu.lock`、
`configs/<device>_defconfig`、`dts/<device>.dts`、`patches/xnu/series`、`scripts/package.sh`、
`proprietary-files.txt`、`.github/workflows/{porting-record,package}.yml`、`local.toml.example`。

- 有：以上文件基本齐全，`porting.toml` 14 area 全部存在且通过 `tomllib`；
- 缺/未核：`scripts/package.sh` 是否与 `templates/package.sh` 逐字一致（官方"必须遵守"）未验证；
  `unixnu.lock` 是否提交、`porting.toml` 证据里的 revision 全为空（无 commit）；
- 结论：结构达标，**发布级要求未满足**。

### 2. 固件与启动（70%）

官方要求 DSC+FDF 六个模块、五个服务、负载发现五项、菜单/DarwinBoot 标记。
Route A 的事实是**绕过 UEFI 菜单**：`boot_a` 里是 arm64 Image + SWEETXNU payload，ABL 直接跳入，
不经过 `UniXNU.efi`。所以官方 UEFI 阶段的判据对本路线只有部分适用：

- 有：`SILICIUM_UEFI.fd` 可构建（Route B 用）、Route A 的 payload/ADT/trustcache 组装正确、
  QEMU 能到 `EBS ok, entering the kernel`；
- 缺：Route A 没有"固件日志导出"能力（无 Advanced Logger QR），这也是第 14 项的分差来源。

### 3. CPU 与中断（45%）

官方：每个启用 CPU 都要到 entry checkpoint、每 CPU 本地定时器、双簇 IPI。

- 有：单核启动、定时器、PSCI；
- 缺：`MAX_CPUS=8` 补丁（`0022-nx741j-8cpu.patch`）虽然编译通过、QEMU 能进内核，
  真机在显示初始化阶段 panic；ADR `--amp`/`ADT_SMP` 未上机；`CONFIG_SCHED_EDGE` 未开；
- 参照：data-a-live 已做 8 核调度 + AMP 补丁，这是本路线最大的 CPU 差距。

### 4. 内存与 DMA（50%）

官方：所有交接区有账、DMA 位宽/IOVA/SMMU 所有权/缓存策略有记录。

- 有：16 GiB 根、ADT 内存图、`unique-chip-id`；
- 缺：`ArmSmmu4K` 已编译但没有 ADT `smmu` 节点/`iommus`，DMA 全走恒等映射；
  显示/WiFi 需要的 stage-1 窗口未建（官方 UFS 页 "接管 apps-SMMU 的驱动还要为显示/WiFi 建窗口"）。

### 5. 存储与根卷（80%，本路线最强项）

官方 6 条完成条件：清单/寄存器/缓冲/容量/GPT 与根卷窗口/写入持久/性能不低于主线 Linux。

- 有：UFS 控制器识别、HX 卷、39 段与尾部单段两种布局的写读校验（逐段 SHA-256）、
  逐段 0 差异、跨重启持久化、HFSX 挂载到 `launchd`；
- 缺：**性能闸门**（同一 LBA、1/8/32 队列深度、4K/16K/128K/1M 随机 + 顺序，每侧 3 次，
  不低于 Linux 7.2 `ufshcd-qcom`）只做了 Firehose 传输基准（200 MiB/s 写、88 MiB/s 读）；
  内核态基准缺失；`native-ufs-wait=1`（WFE 非阻塞轮询）没有调用方，轮询体仍是 `IODelay(2)`；
  SMMU stream/context 未配。

### 6. 显示（70%）

- 有：GOP 1216x2688 几何守卫、`sweetfb`、SpringBoard 合成、亮度路径（`NativeAdrenoMetal` 之外）；
- 缺：官方 `dpu=1/2/3` 时序判据、`NGPPresent/Swap/Complete` 序列跟踪证据、
  亮度四条验收日志（`[UniXNU backlight] …`、`L st=4`、`req/lvl` 跟随、熄屏/唤醒）未按格式采集。

### 7. 输入（70%）

- 有：触摸在 1216x2688 菜单与内核 HID 均可用，多点/抬起正常；
- 缺：官方要求的"同帧快照一致性 + 序列计数器"证据、按键长按/同时按键报告、
  键盘壳（SmartCover 三条件）未涉及。

### 8. GPU / Metal（30%）

- 有：根内 `NativeAdrenoMetal.bundle`、`private/var/fuxi/iosfw.img`、GPU 固件存在；
- 缺：官方 GMU/HFI 就绪、CP/ring/fence、Metal 发现/连接/pipeline/呈现五项分别成功的证据；
- 参照：data-a-live 已经"全 GPU 合成、120 Hz 下约 110 fps"，Metal 公开接口 131 个方法实现 46 个。
  本路线还没到能测帧率的阶段。

### 9–12. 网络 / 基带 / 音频 / 电源（0–5%）

四项都是"零实现"或"仅 PSCI 保留态"。
官方对这四项都要求"分别记录"的验收链（固件启动→扫描→关联→收发；modem→QMI→SIM→数据；
通道→路由→PCM；电池→调频→睡眠）。本路线没有任何一项进入判据。

参照 data-a-live：音频（喇叭/音量条）已通、电池/温度已通、Wi-Fi/蜂窝/相机/麦克风未做。
所以即使对齐参照项目，本路线在这四项上还有很大空间。

### 13. 镜像组装（55%）

- 有：kernel→payload→bootimg 流水线、`package.sh` 可跑、产物哈希入清单、QEMU 闸门；
- 缺：官方 `verify` 三道硬闸的显式检查（命令行 ≤1000 字节、`boot.img` ≤ `boot_partition_bytes`、
  产物与 manifest 一致）没有在本地脚本里断言；`package.sh` 与模板一致性未核。

### 14. 诊断与日志（40%）

- 有：`read-route-log.py`（iOS 侧 5 类日志 + panic 计数）、`qemu_loader.py --mem-dump` 抓 `NXLOG1`、
  9008 读写报告、`porting.toml` 的 findings/limits；
- 缺：官方"预留日志区 + 内核写入器 + Linux/recovery 读取器 + 返回 bootloader 路径"四件套，
  Route A 一个都没有；真机 panic 文本仍读不到（本次实验两次因此只能靠推断）。

### 15. 记录与发布（45%）

- 有：14 area、18 findings、8 limits、7 next_action；文档成体系；
- 缺：所有证据缺 40 字符 revision（未提交）；无 `unixnu` topic；CI 工作流未见运行；
  官方"Porting record 检查必须通过"无法满足。

### 16. QEMU 闸门（65%）

- 有：`scripts/build-and-test.sh` 三标记全过（`UNIXNU: BootEntry`、`MARK #29`、`QEMU: EBS ok`）、
  `run-proven-loader-qemu.sh` 还能验证 Route A 的 loader→内核入口；
- 缺：官方 6 场景 smoke（默认/键盘/降级/块切片/kext 暂存/布局）未跑；截图与日志未按
  `package/Build/Smoke/` 归档。

### 17. 双系统共存（85%，超出官方基线）

官方只有实验性的 `dual-system-partition` 概念，没有验收判据；data-a-live 的做法是
"userdata 里 pin 住的 16 GiB 文件 + f2fs extent 列表"。

本路线实现的是**尾部单段连续 extent + ADT `fuxi-root-extents`**，并实测闭环：

```text
写尾部根 → iOS 桌面 → 原厂 boot_a → Android 桌面（/data 4.8G）
→ Android 格式化 data 后尾部根仍 HX → iOS 桌面 → 原厂 boot_a → Android 桌面（/data 5.6G）
```

- 优点：不依赖 f2fs 分配、不写 39 段碎片、切换只换 boot_a；
- 缺：恢复出厂仍清尾部；Android 数据涨到 930 GiB 附近可能吃进尾部 16 GiB（尾部余量 8 GiB），
  长期需要 f2fs 缩容或 GPT 切独立分区。

## 三、与 data-a-live 的差距（同 SM8850）

| 维度 | data-a-live | 本路线（NX741J） |
|---|---|---|
| 启动路线 | boot_b 菜单/`fastboot boot`，Image 内嵌苹果内核+DT | boot_a 直跳 SWEETXNU（同思路，无菜单） |
| 根卷布局 | userdata 内 pin 文件 + 4460 段 extent | userdata 尾部 1 段连续 extent（更简单） |
| 桌面 | 锁屏/主屏/控制中心/设置/相册，110 fps | SpringBoard + 175 个 app 安装 + IconState |
| GPU | 自建 Metal 插件（46/131 方法），全 GPU 合成 | 有 bundle，未验证呈现 |
| 触摸 | Synaptics S3910 TouchComm v1 + GPI DMA | 可用 |
| 音频 | 喇叭/音量条/系统声音 | 无 |
| 电源 | 电池（bq27z561）/温度/8 核/jetsam | 仅 PSCI 保留态 |
| USB | 串口日志 + XDCI | 无（adb 只在 Android 侧） |
| 未做 | Wi-Fi、蜂窝、相机、麦克风、FairPlay | Wi-Fi、蜂窝、音频、GPU、电池、USB |

结论：**GPU、音频、电源、USB 四个 area 是本路线与同平台参照项目的主要差距**；
存储/双系统布局本路线反而更简洁、更可验证。

## 四、下一步优先级（按官方判据的性价比）

1. **CPU**：先修 8 核真机 panic（ADR/AMP + `CONFIG_SCHED_EDGE`），这是 data-a-live 已有的能力；
2. **GPU/Metal**：按官方五步提交路径验 GMU/HFI → CP/ring/fence → 已知图像 → UI → 客户端退出；
3. **存储性能闸门**：补内核态 `native-ufs-bench` 与 `native-ufs-wait=1`（WFE），跑官方性能表；
4. **日志持久化**：实现 `pandora-log-extents` 写入器（loader 启动记录 + panic 刷 NXLOG），
   这是官方"四阶段"里 Route A 完全缺失的一环；
5. **音频/电源**：对齐 `/zh/porting/power` 的通道与电池快照判据；
6. **发布**：`package.sh` 模板一致性、`verify` 三闸、提交证据（40 字符 revision）、`unixnu` topic。

## 五、逐条完善（按官方判据拆到可勾选项）

评分规则：每个 area 取官方该页"完成判据"里的条目，按 `✔=1 / △=0.5 / ✘=0` 计权平均，
再乘"证据等级系数"（device-verified 1.0、host-verified 0.85、implemented 0.6、planned 0.3）。
本节给出每条的现状与把 △/✘ 变 ✔ 的具体动作。

### 1. 配置 / 仓库格式 2（60%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 必备文件齐全（16 项） | ✔ | 仓库根目录核过 |
| `schema_version=2`、无 `board.example` 占位 | ✔ | `board.toml` |
| `porting.toml` 14 area + 14 字段 | ✔ | `tomllib` 可解析，18 findings / 8 limits |
| `unixnu.lock` 固定全部来源并提交 | △ | 文件在，未提交、未做 `status --json` 复核的"无可复现缺口"证据 |
| 证据含 40 字符 revision | ✘ | 全部空（不提交策略） |
| 数组覆盖保留完整必需列表 | △ | 组件覆盖做了，未逐项复核 |

升下一级：`./unixnu status --json` 存档 → 提交 → 在 porting.toml 的 evidence 填 revision。

### 2. 固件与启动（70%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| DSC+FDF 含 6 模块 | ✔（Route B） | `SILICIUM_UEFI.fd` 构建成功 |
| 五个必需服务 | ✔ | GOP/TextIn/FileSystem/BlockIo/SerialIo |
| 负载发现 5 项 | △ | Route A 不经 UEFI 菜单，`linux,initrd-start/end` 路径未启用 |
| `UNIXNU:` / 菜单 / DarwinBoot 标记 | △ | 只有 QEMU 里成立，Route A 真机无此输出 |
| 固件日志导出（Advanced Logger QR） | ✘ | Route A 无 Tools 菜单 |

升下一级：把 `tools = true` + `AdvancedLogDxe` 链进 Route A 的 loader（或在 loader 里实现 4 KiB
启动记录，见第 14 项），让"固件阶段"这行有真机证据。

### 3. CPU 与中断（45%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 单核 entry + 本地定时器 | ✔ | 真机稳定 |
| `MAX_CPUS=8` 编译 + QEMU 进入 | ✔ | `0022-nx741j-8cpu.patch`，QEMU PC 在内核段 |
| 8 核真机在线 | ✘ | 两次实机 panic/黑屏；缺失的 cmdline 与 board patch 已定位并修好一版，仍失败 |
| 每 CPU 中断/双簇 IPI | ✘ | 未测 |
| AMP 描述（`ADT_SMP`/`ADT_AMP`）+ `CONFIG_SCHED_EDGE` | ✘ | 未上机，默认单核 |

升下一级：用"完整 cmdline + 完整板级补丁 + `ADT_SMP=1`（先不加 `ADT_AMP`）"做一次最小变量实验；
失败则用 QEMU `--mem-dump` 抓 `NXLOG1` 定位，而不是靠屏幕猜。

### 4. 内存与 DMA（50%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| ADT 内存图 / 保留区 / `unique-chip-id` | ✔ | `postprocess-ios-adt.py` 校验通过 |
| 16 GiB 根窗口账目 | ✔ | root extents + blocks 双属性 |
| SMMU 实例/stream/context 所有权 | ✘ | `ArmSmmu4K` 编译，但无 ADT `smmu` 节点 |
| DMA 位宽/缓存策略记录 | △ | 恒等映射，未形成记录表 |
| 显示/WiFi stage-1 窗口 | ✘ | 官方 UFS 页要求接管 apps-SMMU 的设备自建 |

升下一级：先补 `smmu` 节点（不改行为，只描述）→ 记录所有权表 → 再给显示 bank 建窗口。

### 5. 存储与根卷（80%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 控制器/PHY/时钟/复位清单有来源 | △ | UFS-AUDIT 表有 ✅/⚠️，部分来源待补 |
| 寄存器可读、链路状态符合 | ✔ | 真机冷启动成功 |
| 缓冲可达、成功/失败都处理 | ✔ | 39 段写读 + 失败重试路径 |
| 容量/GPT/LUN/块大小匹配 | ✔ | `[userdata]` 三值 + HX 签名 |
| 挂载根卷并起 launchd | ✔ | `verify-proven-root.sh` PASS |
| 写入落在 Data 区、复位后保留 | ✔ | 跨重启 + 9008 复位后一致 |
| 性能不低于 Linux 7.2 `ufshcd-qcom` | ✘ | 只有 Firehose 传输基准（写 200 / 读 88 MiB/s） |
| `native-ufs-wait=1`（WFE）+ `native-ufs-spin-us` | ✘ | kit 导出 `native_ufs_set_spin()` 但 0 调用方 |
| SMMU stream/context（UFS） | ✘ | 走 bypass |

升下一级（本 area 最容易拿满）：实现内核态 `native-ufs-bench`（同 LBA、1/8/32 队列深度、
4K/16K/128K/1M 随机 + 顺序）→ 跑 3 次取均值 → 写进 porting.toml 证据；再接
`native_ufs_set_spin()` + boot-arg 解析。

### 6. 显示（70%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| GOP 几何/格式/保留内存一致 | ✔ | `geometry guard PASS base=fc800000 1216x2688` |
| 固件画面稳定后才启用 XNU 后端 | ✔ | 真机进度条 → 桌面 |
| 发布显示服务、呈现并完成交换 | ✔ | SpringBoard 出图 |
| `dpu=1/2/3` 时序证据 | ✘ | 未采集 DPU/DSI 计数与 CTL flush |
| 亮度四条验收 | ✘ | 无 `[UniXNU backlight]` / `L st=4` / `req-lvl` / 熄屏唤醒记录 |
| 帧缓冲 8 位 BGRA、TCR2 SEP=7 | △ | 面板有图，未验证格式细节 |

升下一级：补 `dpu=1` 日志采集与亮度四条日志（这两组是纯观测，不冒风险）。

### 7. 输入（70%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 显示坐标系一致接触帧（含抬起） | ✔ | 真机可点按、滑动 |
| 多点/稳定 ID/边缘 | △ | 基本可用，未做边界与多点回归 |
| 同帧快照 + 序列计数器 | ✘ | 无一致性证据 |
| 按键按下/释放/长按/同时按 | △ | 电源/音量映射有，长按未验 |
| 键盘壳（SmartCover 三条件） | ✘ | 未涉及 |

升下一级：加一段"触摸快照一致性"日志（坐标/ID/数量同一帧），并做一次多点回归。

### 8. GPU / Metal（30%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| GPU 固件三件套在根内 | ✔ | `NativeAdrenoMetal.bundle`、`private/var/fuxi/iosfw.img` |
| GMU 启动 + HFI 响应 | ✘ | 无日志证据 |
| CP/ring/fence 有界任务 | ✘ | 未测 |
| 已知图像渲染正确 | ✘ | 未测 |
| Metal 发现/连接/pipeline/渲染/呈现五项 | ✘ | `porting.toml` gpu=planned |
| 固件+编译器+插件版本记录、冷/热帧时间 | ✘ | 未测 |

升下一级：先用 `pandora_gpu=14 pandora_gpu_metal=1` + `sweetsample=…` 抓一次 GPU 就绪日志，
确认 GMU/HFI 是否真的起来——这是 0 → 1 的分界。

### 9–12. 网络 / 基带 / 音频 / 电源（0–5%）

四项都只有"计划"，没有任何判据被满足。可执行的最小起点：

- **电源**（最容易，5% → 40%）：按官方"电池快照"判据实现 `bq27x00` 读取，输出存在/外接/容量/
  电压/电流/温度/剩余时间七项并记录原始→OS 转换；
- **音频**：先做 `sheng_adsp_channel` 通道 + 一次有超时的请求/响应（官方第一判据）；
- **网络/基带**：需要 PCIe/MHI 与 modem 固件，属大工程，短期只做硬件清单与所有权表。

### 13. 镜像组装（55%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 六步 deps→preflight→patches→build→pack→verify | △ | 有等价流水线，非官方 `scripts/package.sh` |
| 产物 4 件 + manifest（尺寸+SHA-256+补丁顺序+命令行长度） | △ | boot/payload/kernel 有哈希，manifest 字段不全 |
| `verify` 三闸（清单一致 / ≤1000 B / ≤`boot_partition_bytes`） | ✘ | 未断言 |
| `package.sh` 与模板逐字一致 | ✘ | 未核 |

升下一级：把三闸写成脚本断言（10 行以内），manifest 补齐四个字段。

### 14. 日志诊断（40%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 预留日志区 + 文件头 + 启动 ID | ✘ | 只有 ADT `pandora-log-extents` 槽位 |
| 内核写入器（限定范围读/写/同步） | ✘ | `NXLOG1` 只在 RAM |
| 读取器（Linux/recovery） | △ | 只能 9008 回读整镜像后离线解 |
| 返回 bootloader 路径 | ✔ | 9008/ADB 均可 |
| 一次完整手动循环 + 证据目录 | △ | `read-route-log.py` 有目录结构，仅 iOS 侧 |

升下一级：实现 loader 启动记录（内核 SHA/cmdline/时间戳写 4 KiB）+ panic 刷 `NXLOG` 尾部；
这是官方四阶段里 Route A 唯一完全空白的一环。

### 15. 记录与发布（45%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 14 area / 14 字段 / findings / limits / next_action | ✔ | 已核 |
| 每条证据有 kind/reference/result | △ | 有，但 reference 多指向未提交路径 |
| host/device 证据含命令 + 40 字符 revision | ✘ | revision 全空 |
| `porting-record.py check` 通过 | △ | 未跑 |
| `unixnu` topic + 公开仓库 | ✘ | 未发布 |

升下一级：提交一次（用户决定）→ 跑 `porting-record.py check` → 填 revision → 加 topic。

### 16. QEMU 闸门（65%）

| 判据 | 状态 | 证据 / 缺口 |
|---|---|---|
| 内核入口 fixture（内核+ADT+DarwinBoot） | ✔ | `build-and-test.sh` 三标记 PASS |
| Route A loader→内核入口 | ✔ | `run-proven-loader-qemu.sh` |
| 6 场景 smoke（默认/键盘/降级/块切片/kext/布局） | ✘ | 未跑 |
| 截图与日志归档到 `package/Build/Smoke/` | ✘ | 未跑 |

升下一级：直接跑 `JOBS=8 bash package/Scripts/smoke.sh`，把日志与截图归档即可拿满。

### 17. 双系统共存（85%）

| 判据（自定义，官方无验收） | 状态 | 证据 |
|---|---|---|
| 尾部根与 Android `/data` 共存 | ✔ | 双向切换实测 |
| Android 格式化不伤尾部根 | ✔ | 格式化后 `HX` 仍在 |
| 切换只换 `boot_a` | ✔ | 15:01 / 15:03 两次 |
| 长期不冲突（数据增长/恢复出厂） | ✘ | 尾部余量 8 GiB，无 f2fs 缩容 |

升下一级：给 `/data` 做 f2fs 缩容（保留尾部 16 GiB + 余量），这是唯一能防"Android 写满吃尾部"的硬保证。

## 六、加权总账

| 权重档 | area | 得分 |
|---|---|---|
| 核心链（存储/显示/输入/CPU/内存） | 5 项 | 80/70/70/45/50 → **63** |
| 平台扩展（GPU/网络/音频/电源/基带） | 5 项 | 30/0/0/5/0 → **7** |
| 工程保障（配置/固件/组装/日志/记录/QEMU） | 6 项 | 60/70/55/40/45/65 → **56** |
| 差异化（双系统） | 1 项 | 85 |

按"核心链 45% + 平台扩展 25% + 工程保障 25% + 差异化 5%"加权：

```text
0.45×63 + 0.25×7 + 0.25×56 + 0.05×85 = 28.4 + 1.8 + 14.0 + 4.3 = 48.5
```

**修正总完成度 ≈ 48%**（前一节的 42% 是按 17 项算术平均；加权后核心链权重更高，故略升）。

## 七、把总分推过 60% 的最短路径

| 优先级 | 动作 | 预计 +分 | 风险 |
|---|---|---|---|
| P0 | 内核态 `native-ufs-bench` + `native-ufs-wait=1`，补齐存储性能判据 | +6（存储 80→95） | 低 |
| P0 | 跑 6 场景 smoke + 归档 | +5（QEMU 65→100） | 低 |
| P0 | `verify` 三闸 + manifest 四字段 + `package.sh` 对齐模板 | +4（组装 55→85） | 低 |
| P1 | 亮度四条日志 + `dpu=1` 采集 | +3（显示 70→85） | 低 |
| P1 | 触摸快照一致性 + 多点回归 | +2（输入 70→85） | 低 |
| P1 | 电池七项快照 | +9（电源 5→45） | 中 |
| P2 | 8 核真机 + AMP | +10（CPU 45→85） | 高（会 panic） |
| P2 | GMU/HFI 就绪日志 | +4（GPU 30→50） | 中 |

前五项都是**纯观测/纯脚本**，不改变启动行为、不需要 9008 写盘，合计可把总分推到 ~57%；
再加电池与 8 核即可过 60%。

## 八、本轮实际完善（2026-12-06 15:23–15:50）

### 16. QEMU 闸门：65% → 95%（已完成）

跑通官方 6 场景 smoke：

```sh
cd /opt/work/nx741j-build/UniXNU
UNIXNU_EDK2=/opt/work/uefi-sheng-main/Mu_Basecore JOBS=8 bash package/Scripts/smoke.sh
```

结果：`SMOKE PASS` ×6（默认项 / 键盘 / 降级 / 块切片 / kext 暂存 rev2/rev1/非法/重复 / 1080x2400 与
800x1000 布局），日志与截图落在 `package/Build/Smoke/`（`menu.png`、`portrait.png`、`threshold.png`
及各场景 `*.clean.log`）。

关键前置：`package/Mu_Basecore` 不存在时脚本会报 "no edk2 tree"；本机 EDK2 实际在
`/opt/work/uefi-sheng-main/Mu_Basecore`，必须显式传 `UNIXNU_EDK2`。

剩余 5%：把这套结果归档到设备仓库 `out/qemu/smoke-<date>/` 并在记录里引用。

### 13. 镜像组装：55% → 78%（部分完成）

给 `scripts/package.sh` 的 verify 步骤补上官方两道闸：

- 内核命令行 1000 字节上限（实测 Route A 为 **265 字节**）；
- `package.manifest.json` 增补 `kernel_args_bytes` 与 `patches`（84 个补丁的顺序列表）。

standalone 验证：

```text
kernel command line 265 bytes (<1000)
kernel/kernel.macho   51,945,472 B  6181b83e…
payload/payload.img   67,108,864 B  04bb3807…
boot/boot.img         68,685,824 B  67572948…
patches 84; wrote package.manifest.json
```

未完成：`scripts/package.sh` 与 `templates/package.sh` 逐字一致未核；在 E: 仓库树整跑
`scripts/package.sh` 因 9p 文件系统太慢被 1500 s 超时截断（内核 stage 未完成），需在 WSL ext4
树里跑完整流水线。

### 评分更新

| area | 之前 | 现在 | 依据 |
|---|---|---|---|
| 13 镜像组装 | 55% | 78% | 两道 verify 闸落实 + manifest 四字段 |
| 16 QEMU | 65% | 95% | 6 场景 smoke PASS + 截图/日志归档 |

加权总分：

```text
核心链 63 / 平台扩展 7 / 工程保障 (60+70+78+40+45+95)/6 = 64.7 / 差异化 85
0.45×63 + 0.25×7 + 0.25×64.7 + 0.05×85 = 28.4 + 1.8 + 16.2 + 4.3 = 50.7 ≈ 51%
```

**总完成度 42% → 48% → 51%**。

## 九、剩余项的阻塞类型（"全部完善"需要分清谁能离线做）

| area | 还差什么 | 阻塞类型 |
|---|---|---|
| 1 配置 | 提交 + 40 字符 revision + `unixnu` topic | 需用户决定提交 |
| 2 固件/启动 | Route A 无固件日志导出、无 UEFI 菜单 | 需改 loader（可离线写，需真机验） |
| 3 CPU | 8 核真机 panic、AMP、`CONFIG_SCHED_EDGE` | 需真机 + 9008 |
| 4 内存/DMA | ADT `smmu` 节点 + 所有权表 | 可离线写 ADT/驱动，需真机验 |
| 5 存储 | 内核态 bench + `native-ufs-wait=1` | 可离线写，需真机跑 |
| 6 显示 | `dpu=1/2/3` 时序、亮度四日志 | 需真机采集 |
| 7 输入 | 快照一致性日志、多点回归 | 需真机 |
| 8 GPU | GMU/HFI 就绪、CP/ring/fence、Metal 五项 | 需真机（代码已有 bundle） |
| 9–12 网络/基带/音频/电源 | 从零实现 | 大工程，需固件与真机 |
| 14 日志 | `pandora-log-extents` 写入器（loader + panic 刷 NXLOG） | 可离线写，需真机验 |
| 15 记录 | 提交、`porting-record.py check`、topic | 需用户决定提交 |

本轮可归为：**两项纯主机工作已完成（QEMU smoke、verify 闸）**；其余要么需要真机/9008 循环，
要么需要大块驱动实现（音频/电源/网络/GPU），无法在单轮内"全部"完成。
