# Route A 任务进度表（按阶段，百分数）

口径：每项按"站点完成等级 + 实际可验证证据"折算。100% = 站点要求的证据链齐全（含设备日志）；
50% = 代码在、缺设备验证；0% = 未开始。

---

## A 批 · 离线代码与工具（8 项，均分 **83%**）

| # | 任务 | 进度 | 依据 | 还差什么 |
|---|---|---|---|---|
| A1 | 组件/配置解析（configuration） | 100% | `porting.toml`、`unixnu.lock`、`status --json` | — |
| A2 | 固件与启动链（firmware/boot chain） | 100% | `docs/BOOT-CHAIN-LOG-2026-12-06.md`、loader 双模式 | — |
| A3 | 内核补丁固化（SMP/根设备） | 100% | `scripts/apply-nx741j-smp-root-fixes.py`（剥掉重打校验） | — |
| A4 | QEMU 验证工具链 | 100% | `qemu_loader.py` 文字解码、168 行基线 | — |
| A5 | smoke 归档（产物+ADT+模板指纹） | 100% | `archive-smoke.py`、`smoke/20261206-213345-ufs-launchd` | — |
| A6 | 内核态 UFS 基准 | 70% | `SWEET UFS BENCH read/write` 已实现并通过 QEMU 回归 | 缺站点要求的 `linux-ufsbench.py` 同 LBA 对比 |
| A7 | `native-ufs-wait` 接线 | 50% | `sweet_ufs_wait_ready()` 有界轮询 + 超时日志 | **语义错**：站点要求 WFE + `native-ufs-spin-us`，当前是 `delay(5000)` 阻塞轮询 |
| A8 | 日志持久化写入器 | 40% | 区域/extents、128 KiB 环形缓冲、panic 钩子、9008 读取器 | 写入器未打通（payload flush 不写、驱动 extent 守卫、疑似只读挂载）；色带判定器待一次刷机 |
| — | `package.sh` 模板一致性 | N/A | 两仓库均无 `package.sh`；`check-package-templates.py` 已就位 | 需在框架仓库出现模板后才适用 |

---

## B 批 · 真机（11 项，均分 **34%**）

| # | 任务 | 进度 | 依据 | 还差什么 |
|---|---|---|---|---|
| B1 | UFS 根挂载 | 100% | 照片：`bsd_init` 全过、`bsd_init: calling launchd` | — |
| B2 | UFS 写通道（`ufsrw=1` 可写） | 60% | 驱动写路径在；日志区写不进去 | 确认卷是否只读（色带判定器）；把日志区登记为可写 pinfile |
| B3 | 8 核 SMP | 40% | 崩溃点已定位（写型数据中止 `FAR 0x8c5004000`）、`gPMGR` 空指针已加保护 | 未修复；需 MMU 前探针或 `ml_io_map` UART 抓首个成功 CPU |
| B4 | 显示时序与 FB | 80% | `NX741J FB: geometry guard PASS`、`SWEET FB ... default surface 1` | 缺站点要求的时序四日志 |
| B5 | 亮度接口 | 10% | 仅 backlight stub 打印 | `backlight=1` 服务、GENI I2C 亮度编码/回读、`IODisplayParameters` min/max/value、渐变 |
| B6 | 触控（TCM） | 25% | `docs/TOUCH-TCM-DRAFT.md`、ADT 节点 | 传感器协议、触点 ID/坐标映射、一致性取证 |
| B7 | 按键/电源键 | 30% | `ButtonProbe` 路径存在 | 映射与按压取证，`backboardd` 侧确认 |
| B8 | GPU GMU/HFI | 0% | — | GMU 寄存器/中断/SMMU stream、ZAP 固件、HFI 响应 |
| B9 | Metal/Turnip 呈现 | 0% | — | NativeAdreno、Metal 插件、pipeline 预编译 |
| B10 | 电池 7 字段快照 | 0% | — | 电量/电压/电流/温度/满充状态/SOH/循环 |
| B11 | 用户态到 SpringBoard | 30% | launchd 已起（照片） | 桌面未起；原因未知，需日志通道 |

---

## C 批 · 子系统（5 项，均分 **0%**）

| # | 任务 | 进度 | 还差什么 |
|---|---|---|---|
| C1 | 音频 DSP | 0% | DSP 固件、codec、时钟、路由、播放/录音 |
| C2 | Wi-Fi | 0% | 端点、SMMU stage1 窗口（`wifi=2`）、OS 网络接口 |
| C3 | 基带 | 0% | 参考实现（data-a-live）也未做，需模型/EFS/NV 输入 |
| C4 | USB | 0% | AppleUSBXDCI/XHCI、UCSI、eUSB2、QMP PHY |
| C5 | 蓝牙 | 0% | 需 Wi-Fi 先通 |

---

## 汇总

| 阶段 | 均分 | 权重后 |
|---|---|---|
| A 批 | 83% | 42% |
| B 批 | 34% | 34% |
| C 批 | 0% | 0% |
| **Route A** | **≈ 45%** | — |

## 最该先做的四项

1. 日志写入器（A8）：一次刷机读色带即可定性，A 批收尾的唯一硬缺口；
2. `native-ufs-wait` 改 WFE 语义（A7）：纯离线；
3. UFS 基准对齐站点（A6）：跑 `linux-ufsbench.py` 取 Linux 侧数值；
4. 8 核 SMP（B3）：决定能否进入用户态多核调度。

---

## 2026-12-06 22:00 更新

| 任务 | 原进度 | 现进度 | 说明 |
|---|---|---|---|
| A7 `native-ufs-wait` | 50% | **90%** | 改为站点要求的语义：`native-ufs-wait=1` 用 WFE 等待、`native-ufs-spin-us`（默认 200 µs）封顶；默认关闭时退回 `delay(5)`。kernel `bda408af…`，QEMU 回归 168 行 / `SWEET UFS` 12 行。剩 10% 为真机验证。 |
| A6 UFS 基准对比 | 70% | 70% | `linux-ufsbench.py` 与 `package/linux-log/ufsbench.c` **本机两仓库都不存在**（属 UniXNU-sheng 参考板工具），需要先取得这两份输入才能做站点要求的对比。 |
| B3 8 核 SMP | 40% | **45%** | 判别实验：`ADT_SMP=1` + `maxcpus=1` 仍然 0 行输出 → 崩溃与"开次核"和"CPU 数"都无关，发生在 ADT 解析之前/当时。下一步需 MMU 前物理地址 UART 探针。 |

A 批现均分约 **88%**（A1–A5 100%、A6 70%、A7 90%、A8 40%、模板项 N/A）。

## 2026-12-06 22:15 更新（B3 定位）

| 任务 | 原进度 | 现进度 | 说明 |
|---|---|---|---|
| B3 8 核 SMP | 45% | **60%** | 入口探针（`start.s` `common_start`，MMU 未开，物理写 PL011）证明：`ADT_SMP=1` 时 `KE` **仍会打印**，说明内核入口执行了、崩在入口之后 `arm_vm_init` 之前。结合首次异常 `FAR 0x8c5004000`（恒等映射阶段的越界物理地址），问题锁定在 MMU 打开到早期 C 初始化之间的页表/percpu 映射计算。 |

B 批均分升至约 **37%**。
