# Route A 状态交接（2026-12-06 收尾快照）

目标：NX741J（ZTE Z80 Ultra / SM8850）iOS 16.7.16 Route A 分 A→B→C 三批推进。

## 一、首要结论（这轮之前的关键突破）

本地内核此前"显示初始化后黑屏"的根因不是 UFS、不是 8 核、也不是显示时序，而是两处平台缺口：

1. **`ml_set_max_cpus()` 无人调用** → `kperf_init_early() → ml_wait_max_cpus()` 永久等待。
   修复：`osfmk/kern/startup.c` 里 `vm_set_restrictions()` 之后显式发布 CPU 数。
2. **根设备只有 IOKit 路径** → `IOFindBSDRoot()` 等 `BSD Name = ufsroot0` 的 IOService，
   而本移植只注册 bdevsw。修复：`IOFindBSDRoot()` 入口先调用 `sweet_ufs_rootdev()`。

修复后单核内核在 QEMU 里可走到 `SWEET UFS: step 7`（host 接管失败属预期，QEMU 无 UFS 控制器）。

## 二、A 批（离线代码/工具）

| 项目 | 状态 | 证据 |
|---|---|---|
| 启动修复脚本化（可重复构建） | ✅ 完成 | `scripts/apply-nx741j-smp-root-fixes.py`；`_tmp/check-smp-fixes.sh` 双向校验通过 |
| QEMU 屏幕文字解码修复 | ✅ 完成 | `proven-loader/tools/qemu_loader.py`（alpha 不敏感、1x/2x、内核 Mach-O 字体回退）；`out/proven-route/qemu-r30e/fb.txt` 168 行 |
| 早期日志通道 | ⚠️ 失败并回退 | 直接写 `0x09000000` 在 MMU 打开后属未映射 VA，探针自身导致黑屏；正确做法是先用 `ml_io_map` 映射或放在 MMU 之前 |
| UFS 内核态基准/`native-ufs-wait` 接线 | ⏳ 未做 | 驱动已有 `ufs_device_active`、TUR、extents 路径，缺基准与等待接线 |
| ADT smmu 节点与 DMA 所有权表 | ◐ 部分 | `mkadt_nx741j.py` 的 `--smmu`（`ADT_SMMU=1`）可产出描述性节点；驱动改为优先读 ADT `/smmu` 窗口；`docs/DMA-OWNERSHIP-2026-12-06.md` 存在 |
| `package.sh` 模板一致性与 smoke 归档 | ⏳ 未做 | — |
| 日志持久化写入器 | ◐ 部分 | `osfmk/console/serial_general.c` 有 128 KiB `NXLOG1` 环形缓冲；`debug.c` 在 panic 时调用弱符号 `nxl_log_flush()`；缺**周期性落盘**（hang 时无日志） |

## 三、B 批（真机）

| 项目 | 状态 | 证据 |
|---|---|---|
| UFS 根挂载 | ⏳ 等真机 | 镜像 `out/proven-route/boota-ufs-steps.img`（sha `de367664…`），屏幕有 step 1–10 逐段打印；清单见 `docs/DEVICE-UFS-STEPS-CHECKLIST.md` |
| 8 核 / SMP | 🔴 已定位未修复 | 带 `ADT_SMP=1`（次核 `state=running`）必然早期崩溃：首次异常为**写**型数据中止 `ESR 0x96000050, FAR 0x8c5004000, ELR 0x4020290c`（恒等映射阶段），随后是 `check_exception_stack` 里的二次异常循环；与 PSCI conduit、QEMU CPU 数无关；`gPMGR` 空指针保护未能解决，说明更靠前（拓扑/CPU 数据结构准备） |
| 显示时序与亮度日志 | ⏳ 未做 | 现有 `AppleCLCD` start、`SWEET FB` geometry、backlight stub 打印可作起点 |
| 触摸一致性 | ⏳ 未做 | — |
| GPU GMU/HFI | ⏳ 未做 | — |
| 电池快照 | ⏳ 未做 | — |

## 四、C 批（音频 DSP、Wi-Fi、基带、USB）

未开始。

## 五、关键资产

| 资产 | 路径 / sha |
|---|---|
| 可刷真机镜像（UFS 逐段打印） | `out/proven-route/boota-ufs-steps.img` / `de3676645b079aa84f43e85e952cfc7395b196514c2b6c1b0bfd8f781c905218` |
| 当前重建产物 | `out/proven-route/build-8cpu-c4/loader-boot.img` / `ba6c283d5f29ce25f1fe20bcf7d750a9baefa61edb886c0382f3b136e4a3f055` |
| 回滚镜像（k39，可进 iOS 桌面） | `out/proven-route/build-tail/loader-boot.img` / `0e89a24786c50af8…` |
| SMP 探针 | `_tmp/qemu-smp-probe.sh`（8 秒、4 vCPU、只留 `-d int,guest_errors`） |
| 诊断长文 | `docs/B-BATCH-8CPU-DIAG-2026-12-06.md` |

## 六、下一步（按优先级）

1. 进 9008 刷 `boota-ufs-steps.img`，按清单记录 step 停点（真机第一次 UFS 逐段取证）；
2. 依据 step 结果修 UFS（SMMU 窗口、host 接管、UIC 链路、TUR）；
3. SMP：把探针放到 MMU 打开之前（`start.s`）或改用 `ml_io_map` 映射的 UART，抓"最后一个成功处理的 CPU"；
4. A 批剩余：日志周期性落盘、内核态 UFS 基准、`package.sh` 模板与 smoke 归档；
5. B 批其余项与 C 批按序推进。

## 七、A 批收尾（2026-12-06 20:1x，第 40 轮）

新增 `scripts/archive-smoke.py`：把一次"QEMU 已验证"的启动产物集归档成可追溯快照：

```sh
python3 scripts/archive-smoke.py out/proven-route/build-8cpu-c4 --tag ufs-steps
```

产出 `out/proven-route/smoke/<时间戳>-<tag>/`，内含 `Image`、`payload.bin`、`phone.adt`、
`loader-boot.img`、`kernel.macho` 与 `manifest.json`（sha256、大小、ADT 关键事实）。

实测（`out/proven-route/smoke/20261206-191254-ufs-steps/`）：

```json
adt: {"has_apps_smmu_node": false, "has_log_extents": true,
      "has_psci_node": true, "has_ufs_node": true,
      "size": 24176, "smp_running_cores": 1}
```

`kernel.macho` `4b51051b…`、`loader-boot.img` `ba6c283d…`，与真机待刷镜像 `de367664…` 同源
（后者仅多出 `boota-ufs-steps.img` 的 16 字节头差异之外的打包封装）。

这样每次准备刷机前都能先把"这套镜像到底验证过什么"留档，A 批的"smoke 归档"项完成。
