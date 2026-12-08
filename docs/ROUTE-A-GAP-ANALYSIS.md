# Route A 完成度分析（按站点标准逐项对照）

依据：

- unixnu.com 移植指南：[总览](/zh/porting/)、[移植设备](/zh/porting/steps)、[UFS 移植](/zh/porting/ufs)、
  [显示与亮度](/zh/porting/display)、[抓取日志与自动启动测试](/zh/porting/log-capture)、
  [设备适配记录](/zh/porting/records)（含完成等级定义）。
- yechenan/data-a-live README（小米 17 Pro / SM8850 上原生长跑 iOS 16.7.16 的参考实现）。
- 本仓库 `porting.toml` 的 14 个 area 与 `docs/` 下的证据。

## 一、站点规定的完成等级

| 等级 | 必须给出的证据 |
|---|---|
| `planned` | 所需输入和下一步 |
| `implemented` | 源码引用与实现范围 |
| `host-verified` | 主机命令、完整源码提交、结果和可访问日志 |
| `device-verified` | 设备命令、完整源码提交、结果，以及**标明设备、组件和镜像**的日志 |
| `not-applicable` | `limits` 里的范围说明，组件列表为空 |

站点另外要求每个 area 记录 `inputs`、`procedure`、`findings`、`completion`、`limits`、`next_action`、`evidence`。

## 二、本仓库 14 个 area 的当前等级

| area | 现状 | 站点要求下还缺什么 |
|---|---|---|
| configuration | implemented | 无（属实现即达标） |
| firmware | implemented | 无 |
| cpu | implemented | **缺 `device-verified`**：8 核未起来（`ADT_SMP=1` 早期写型数据中止） |
| memory | implemented | 缺真机 SMMU/DMA 窗口取证 |
| storage | host-verified | 已在真机走到挂载 launchd（见证据 E1），**可升 device-verified**，但缺规范的设备日志（设备/组件/镜像三元组） |
| display | host-verified | 缺亮度四日志（`IODisplayParameters.brightness` min/max/value 与 req 递增） |
| input | host-verified | 缺触点一致性取证 |
| gpu | planned | 完全未实现（GMU/HFI、NativeAdreno、Metal 插件） |
| network | planned | Wi-Fi 未实现 |
| audio | planned | DSP 未实现 |
| power | planned | 电池 7 字段快照未做 |
| packaging | host-verified | 站点要求 release 或 CI 产物链接；本仓库无 `package.sh`，需说明 |
| diagnostics | implemented | 日志持久化写入器未打通（见第三节） |
| security | implemented | 无 |

## 三、按站点条目的逐项对照

### 3.1 UFS（站点 /zh/porting/ufs）

站点要求：

1. 控制器/PHY/时钟/链路寄存器按宽度读取，SMMU 窗口独占；
2. 接管固件遗留状态，请求列表独占，最多 32 条命令，页对齐零拷贝 DMA；
3. 轮询**不要阻塞**：`native-ufs-wait=1` 用 WFE 等待，上限 `native-ufs-spin-us`；
   有线程等 CPU 时提前睡眠；中断屏蔽/抢占关闭/panic 路径仍用 `IODelay`；
4. 与主线 Linux（`ufshcd-qcom`）同 LBA 同序列对比：`scripts/linux-ufsbench.py` +
   `package/linux-log/ufsbench.c`，产出 `bench.txt`；
  参考板型 1 MiB 读 1 队列 2.2 GB/s、8 队列 3.7 GB/s（Linux 1.3 / 1.9）。

本仓库现状：

| 站点要求 | 本地实现 | 等级 |
|---|---|---|
| 控制器寄存器/链路读取 | `package/sweet-ufs/sweet_ufs.c`（step 1–10 逐步打印） | implemented |
| SMMU 窗口与 stage1 | 读 ADT `/smmu`；`ADT_SMMU=1` 生成描述性节点；无窗口时非致命 | implemented（`DESIGN-ufs-smmu-iova0.md`） |
| 零拷贝 DMA / 64 KiB bounce | 有；1 MiB 与 256 KiB 在本平台 `kmem_alloc_contig` 卡死，故 64 KiB | implemented |
| **`native-ufs-wait=1` 的 WFE 语义** | 本轮加了 `sweet_ufs_wait_ready()`，但用的是 `delay(5000)` 轮询——**与站点相反**（站点要求 WFE，禁止阻塞轮询） | **不符合** |
| 与 Linux 对比的基准 | 本轮加了内核态 `SWEET UFS BENCH`（16×64 KiB 读、256 块写）；**未做** `linux-ufsbench.py` 对比 | 部分 |
| 根卷挂载 | 真机 `bsd_init: calling launchd`（证据 E1） | device 级现象已具备，日志未规范 |

结论：UFS 的**功能链已通**（根挂载成功），但站点的两条验收（WFE 等待、Linux 对比基准）都未满足，
所以 storage 只能记 `host-verified`，升 `device-verified` 前必须补齐"设备/组件/镜像三元组日志"。

### 3.2 显示与亮度（站点 /zh/porting/display）

站点要求：控制器能力与 DSI 命令、交换完成通知与 IOSurface 生命周期、
`dpu=` 三档行为、亮度接口（本 OS 为 `IODisplayParameters.brightness` 的 min/max/value，
`brightness` + `FadePeriod` 渐变，最长 5 秒每 16 ms 一步）、`backlight=1` 启动服务、
验证项（拖滑块时 `req` 增加、`lvl` 与面板亮度跟随）。

本仓库现状：`AppleCLCD` start、`SWEET FB: geometry 1216x2688 stride 4864`、
`NX741J FB: geometry guard PASS`、backlight stub 打印已具备；**亮度接口未接**（无 `backlight=1` 服务、
无 GENI I2C 亮度编码/回读），因此 display 保持 `host-verified`。

### 3.3 日志持久化写入器（站点 /zh/porting/log-capture + /zh/porting/ufs）

站点要求：**预留日志区域 + 内核写入器 + Linux 或 recovery 读取器**，
产物是"内核消息缓冲和诊断快照"；读取器要在可启动的环境里跑；
`log=1 boot-ui-trace=1` 用于抓用户态停滞栈（含 `BootProcessWorker.c` 采样、PAC 处理）。

本仓库现状：

- 区域：`nxlog-region.img` + extents（tail-log，LBA 246740987..246742010，4 MiB）已就位；
- 内核写入器：环形缓冲 + panic 弱符号钩子在；**四条写入路径都未在真机写成**
  （payload `nxl_log_flush` 不写、驱动 `fx_write_allowed` 只放行根镜像 extents、放开后仍读不到、
  怀疑根卷只读）；本轮已加"色带判定器"待一次刷机判读；
- 读取器：用 9008 直读（非站点推荐的 Linux/recovery 环境），但可用。

结论：diagnostics 仍 `implemented`，**这是 A 批唯一未闭环项**。

### 3.4 打包与发布（站点 /zh/porting/packaging、/zh/porting/records）

站点要求 release 或 CI 产物链接；本仓库与框架仓库**都没有 `package.sh`**，
本仓库用 `scripts/archive-smoke.py` 记录产物 + ADT 事实 + 模板指纹，
可作为等价证据，但需在 records 里写明 `limits`。

### 3.5 与 data-a-live 参考实现的差距

| 维度 | data-a-live（同 SoC） | 本仓库 |
|---|---|---|
| 内核 | 自建 xnu-8796，8 核全用 | 同版本内核；**8 核未起**（SMP 早期数据中止） |
| 存储 | ShengUfs 接管，`ufsrw=1` 才允许写；日志是**三个 pinfile 之一**（根/日志/固件包） | 同机制，日志窗口尚未作为可写 pinfile 打通 |
| 用户态 | launchd → SpringBoard → 桌面，GPU 合成全部界面 | launchd 起来了，SpringBoard 未起 |
| 图形 | NativeAdreno + NativeMetal + Metal 插件，120 Hz | 未实现 |
| 分区策略 | 测试用 `fastboot boot`（仅内存），开机菜单写一次 `boot_b` | 用 `boot_a` + 9008，efisp 作为备选注入点 |
| 页大小 | 4 KiB 内核 vs Android 16 KiB，需重算共享内存 | 同 4 KiB |

由此得到的优先级：**SMP 与日志写入器是通往 data-a-live 状态的两道门**，
之后才是显示亮度与 GPU。

## 四、Route A 完成度（按批次）

| 批次 | 完成度 | 判定依据 |
|---|---|---|
| A 批（离线/工具） | **85%** | 修复脚本化、QEMU 解码、smoke 归档（含模板指纹）✅；UFS 基准 ✅（缺 Linux 对比）、native-ufs-wait ❌语义相反；日志写入器 ❌ |
| B 批（真机） | **40%** | 根挂载 + launchd ✅（照片证据）；SMP ❌ 已定位未修；显示亮度、触摸、GPU、电池未做 |
| C 批（音频/Wi-Fi/基带/USB） | **0%** | 未开始 |
| **Route A 合计** | **≈45%** | A 0.85、B 0.40、C 0 |

## 五、下一步（按站点验收顺序）

1. **日志写入器**：把日志窗口登记为可写区域（对照 data-a-live 的 pinfile 做法），
   用现成色带判定器一次刷机确认卷是否只读；这是 A 批收尾的唯一硬缺口。
2. **native-ufs-wait 改成语义正确的实现**：WFE 等待 + `native-ufs-spin-us` 上限，
   仅在不允许睡眠的路径退化为 `IODelay`（当前 `delay(5000)` 需替换）。
3. **SMP**：把早期探针放到 MMU 打开之前（`start.s`）或用 `ml_io_map` 映射 UART，
   抓第一个成功处理的 CPU，定位 `FAR 0x8c5004000` 写型中止。
4. **UFS 基准对齐站点**：跑 `linux-ufsbench.py` 取得 Linux 侧数值，与本内核 `SWEET UFS BENCH` 对比。
5. 之后按站点顺序进入显示亮度 → 触控 → GPU。

## 六、证据登记

| 编号 | 内容 |
|---|---|
| E1 | 真机启动照片：`bsd_init` 全过、`triggering transition to launchd`、`bsd_init: calling launchd`（2026-12-06，镜像 `de367664…`/`c558c67a…` 同源内核） |
| E2 | QEMU 基线：`out/proven-route/qemu-task2/fb.txt` 168 行、`SWEET UFS` 12 行 |
| E3 | smoke 归档：`out/proven-route/smoke/20261206-213345-ufs-launchd/manifest.json` |
| E4 | 9008 日志区四次读取均为全 0：`nxlog-read-20261206-203303/203331/204114/212137` |

## 七、补充：站点其余页面对 Route A 的具体要求

### 7.1 驱动适配顺序（/zh/porting/drivers）

站点给出固定顺序：UFS → 显示 → 触控/按键 → …… → USB，并要求每项能力在 `porting.toml` 记录
源码版本、固件、启动参数、命令、产物路径、最后成功阶段和结果，且区分"源码检查 / 主机检查 / 设备观测"。
我们的顺序与之一致，但**设备观测一栏几乎为空**（除 storage 的照片证据）。

### 7.2 GPU（/zh/porting/gpu）

站点要求的最小闭环：

1. 匹配 GPU 代际与 OS ABI，收集 GPU/GMU 寄存器、中断、SMMU context 与 stream ID、固件
   （`a740_zap.mbn`）、电源域、时钟/电压档位、互连投票、RAM 保留区、扫描输出布局；
2. `NativeAdrenoGmuPlatform::bind/services` 绑定映射窗口与计时器，**确认 GMU 启动与 HFI 响应**；
3. ArmSmmu4K context 所有权、stream 选择、地址宽度、缓存维护；TLB 失效策略（≤512 页逐页 TLBIVAL，
   更多按 ASID）；
4. 桌面帧路径的性能规则；pipeline 预编译（250 ms 内 >8 个命令缓冲算忙，120 Hz 空闲桌面约 6 个）。

本仓库：**一项都未开始**（`gpu = planned`，无 GMU/HFI、无 ZAP 固件、无 Turnip/Metal 插件）。

### 7.3 适配记录（/zh/porting/records）

站点要求每个 area 至少含 `inputs`、`configuration`、`procedure`、`findings`、`completion`、
`limits`、`next_action`、`evidence`，并按完成等级标注。我们的 `porting.toml` 有 14 个 area，
结构基本符合，但：

- 缺 `device-verified` 条目（storage 具备条件但日志未按"设备/组件/镜像"三元组登记）；
- `gpu`/`network`/`audio`/`power` 缺少具体 `next_action` 与缺失输入清单。

### 7.4 与 data-a-live 的进度对照（同 SM8850）

| 里程碑 | data-a-live | 本仓库 | 差距 |
|---|---|---|---|
| 内核启动到 launchd | 已有 | 已有（照片证据） | 基本持平 |
| 8 核 SMP | 8 核全用 | 一次核即崩 | **落后** |
| 显示合成 | GPU 合成整个界面，120 Hz | 仅控制台文本 | **落后** |
| SpringBoard | 已到桌面 | 未到 | **落后** |
| 亮度/触控/按键 | 可用 | 未做 | 落后 |
| 电源/温度/电池 | 有 6 板热敏 + 电池温度估算 | 未做 | 落后 |
| 音频 DSP | 功放/播放可用，麦克风/扬声器路径未通 | 未做 | 落后 |
| USB | 仅充电 | 未做 | 持平 |
| Wi-Fi / 蜂窝 | 未做 | 未做 | 持平 |
| 日志持久化 | `/data/local/tmp/ioslog.img` 8 MiB，`tools/ios_test.sh` 自动取回 | 未打通 | **落后** |

结论不变：**A 批 85%、B 批 40%、C 批 0%，Route A 合计约 45%**。
瓶颈集中在"日志可观测性"与"8 核启动"两处，二者都是 data-a-live 已经跨过的坎。
