# CPU 与内存审计（2026-12-06）

对照官方 [平台、内存与 OS 服务](https://unixnu.com/zh/porting/platform) 与
`data-a-live`（SM8850 / pandora）的实际做法，逐条核对 Route A 的 CPU/内存实现。
产物：`out/proven-route/rebuild-20261205-adtfix/phone.adt`。

## 一、CPU 拓扑（官方要求 1）

官方要求记录并核对：CPU MPIDR affinity、启动 CPU、启用核、PSCI 方法、GIC 版本、
distributor/redistributor 范围与步长、定时器频率、中断描述。

| 项 | 本机值 | 来源/证据 | 状态 |
|---|---|---|---|
| MPIDR | `0x000,0x100,0x200,0x300,0x400,0x500,0x10000,0x10100` | ADT `cpuN/reg`，取自 stock DT | ✅ |
| 启动 CPU | cpu0（MPIDR 0） | ADT `cpu0/state=running` | ✅ |
| 启用核 | 默认 1，`--smp` 时 8 | ADT `state`；运行镜像默认单核 | ⚠️ 8 核未上机验证 |
| PSCI | `arm,psci-1.0`，`method=smc` | ADT `/psci` | ✅（声明式） |
| GIC | GICv3，GICD `0x17000000`+`0x10000`，GICR `0x17080000`+`0x200000`，8 个 redistributor，步长 `0x40000` | `mkadt_nx741j.py` 常量 + ADT `gic/reg`（相对 `SOC_BASE=0x01000000`） | ✅ |
| 定时器 | 19.2 MHz（`timebase-frequency`），虚拟定时器 PPI 27 | 每 CPU 节点 + `gic/virtual-timer-intid` | ✅ |
| `cpus=8` 启动参数 | 只是上限；ADT `state` 决定实际拉起几核 | `scripts/check-proven-route.py` 新增一致性检查 | ✅ |
| 内核 CPU 上限 | **原为 `MAX_CPUS 4`**，与 8 个 ADT CPU 节点矛盾 | `pexpert/pexpert/arm64/board_config.h` | ✅ 已修（patch 0022） |

### 本次修复：`MAX_CPUS 4 → 8`

`board_config.h` 的 `ARM64_BOARD_CONFIG_BCM2837` 块一直写着 `MAX_CPUS 4`，而 ADT
从很早以前就描述 8 个 CPU。`ml_parse_cpu_topology` 把 CPU 写进 `topology_info.cpus[]`
（长度 `MAX_CPUS`），release 构建里 `assert(cpu->cpu_id < MAX_CPUS)` 是空操作，
因此第 5 个核起就越界写相邻的 `topology_info` 字段。这解释了此前为什么"改一点 ADT
里的属性，QEMU 里的故障点就变"。

新增 `patches/xnu/0022-nx741j-8cpu.patch`（只改这一行，`MAX_CPU_CLUSTERS` 保持 1，
与 data-a-live 的 `MAX_CPUS 8 / MAX_CPU_CLUSTERS 1` 一致）。验证：

```text
git apply --check                                    APPLY_CHECK_OK
./unixnu build kernel（ext4 树，16 jobs）            基线编译+全部 archive 通过，
                                                     仍停在已知 prelink 报错
```

### 能效簇 / 性能簇（官方要求 `unixnu,cluster-type` + 调度器补丁）

| 项 | 官方 | 本机 |
|---|---|---|
| 板级 DTS 标记 | 每 CPU `unixnu,cluster-type = "E"/"P"` | 未标记（保持同构 SMP） |
| ADT `cluster-type` | `'E'`/`'P'` 整数 | 默认 `0`；`--amp` 才写 E/P |
| 调度器补丁 | `zzyf-sheng-amp.patch`（UI 线程留 P 簇） | 未纳入 series |
| 内核 Edge 调度器 | `CONFIG_SCHED_EDGE` | **未启用**（kernel 镜像里 `sched_edge` 符号为 0） |

QEMU 实测（2026-12-05）：仅把 `cluster-type` 改成 E/P 就会在 console 初始化前 data abort，
加 `cluster-id` 分离也一样。原因正是缺调度器补丁/Edge：内核按 P 簇建 pset，但没有任何
迁移策略与 per-cluster 初始化。因此 `--amp` 保持 opt-in，等补丁纳入后再生效。

补丁本体在本机可用：`/opt/work/gpu/UniXNU-sheng/patches/xnu/zzyf-sheng-amp.patch`
（128 行，3 个文件：`__ARM_AMP__`、`MAX_CPU_CLUSTERS 2`、Edge 默认 P 簇 + UI 不迁 E 簇）。

### PMGR 符号

| 项 | 状态 |
|---|---|
| `ApplePMGR` kext（预链接） | ✅ 运行内核里有完整 kext 与大量 `ApplePMGR:` 日志串 |
| `sheng_pmgr_run`（`nx741j-pmgr-hook.patch` 的钩子） | ❌ 运行内核里 0 处；当前源码 `bsd_init` 已调用，**源码领先于二进制** |
| 生效前提 | 需要重新链接内核（prelink 修好后），并由 `build-sheng-platform-power` archive 提供该符号 |

## 二、内存与 DMA（官方要求 2）

官方要求：逐 DMA 设备记录地址宽度、PA→IOVA 映射、SMMU 实例/stream/context 归属与缓存策略。

| 设备 | 地址宽度 | 当前映射 | SMMU | 证据 |
|---|---|---|---|---|
| `sweet-ufs` | 36-bit DMA 窗口（闸门校验） | 恒等（PA=IOVA） | 未实例化 | ADT extent 表 + `boot-check.json` |
| `gpu` / `disp0` | 36-bit | 恒等，framebuffer `0xfc800000` | 未实例化 | ADT `disp0`、loader 常量 |
| `sweet-fbcon` | — | 恒等 | 不适用 | ADT |
| `gic`/`wdt`/`touch`/`backlight` | MMIO | 恒等 | 不适用 | ADT |

- `ArmSmmu4K` 已编入：内核镜像里 17 个符号（`ArmSmmu4KAttachStreams`、`BindMmio`、
  `Build`、`CheckFaultedStreams`…）。
- 但 **ADT 里没有 `smmu` 节点，也没有任何 `iommus` 引用**，所以 `ArmSmmu4K` 不会被
  匹配、不会建页表——今天所有 DMA 都是恒等映射（这也是 UFS 能在 `0x8c…` 上跑通的原因）。
- 官方要求的 stream/context 归属表还缺输入：stock DT 里没有 `iommu` 节点，
  需要从 Android 侧读 `arm-smmu` 的 stream ID（`adb` 当前 `unauthorized`，暂不可得）。

### 交接内存

- DRAM 基址 `0x80000000`（board.toml）；Route A 的内核管理区是 `0x8c0000000 + 0x13ff00000`（ADT `dram-base/size`）。
- SMEM `0x81D00000/0x200000` 仍缺内容（XBL 初始化），阻塞 RPMh。
- 保留区 51 个、splash `0xFC800000/0x2B00000`、FD `0xFF300000/0x400000` 已记录。

## 三、结论

| 子项 | 完成度 | 说明 |
|---|---|---|
| 拓扑/中断/定时器事实 | 95% | 全部有 ADT 证据 |
| 8 核能力 | 60% | 内核上限已修，`--smp` 未上机 |
| 能效/性能簇 + AMP | 15% | 补丁未纳入、Edge 未启用 |
| PMGR 钩子 | 40% | kext 在，钩子未进二进制 |
| 内存映射/保留区 | 75% | SMEM 缺 |
| DMA/SMMU | 40% | 驱动已编入，无实例/无 stream 表 |

**综合 ≈ 72%**（原 70%；上限修复＋检查项补齐抵消了"分簇仍未落地"）。

## 四、下一步

1. 修 prelink（`External PC-relative encoding`），才能产出带 `sheng_pmgr_run` 与
   `MAX_CPUS 8` 的新内核；
2. 纳入 `zzyf-sheng-amp.patch` 并打开 `CONFIG_SCHED_EDGE`，再用 `--amp` ADT 上机；
3. `adb` 授权后读 `arm-smmu` stream ID，补 SMMU 节点与 `iommus` 引用；
4. 取 SMEM 内容，解锁 RPMh。

## 八、8 核内核构建与 QEMU 闸门（2026-12-06 02:30–02:38）

此前 prelink 的 `External PC-relative encoding at 0xfffffff005b8c4ec` 复现失败，实际阻塞在构建输入而不是 prelink 本身。
按顺序修掉四个输入问题后，内核与 payload 都产出了：

| 阻塞 | 原因 | 处理 |
|---|---|---|
| `source ShengUfs: /opt/work/work-local/ShengUfs-canoe is not a directory` | 本地源目录被改名，只剩 `.bak-fd420df` / `.fd420df-backup` | 以 `/opt/work/work-local/ShengUfs-99d8bcd3`（含 display bank TCR2 SEP 修复）建 `ShengUfs-canoe` 符号链接 |
| `patch missing: 0002-bcm2837-drop-panic-log-paddr.patch` | 用设备仓库的 `series` 覆盖了 WSL 侧设备仓库 | `git checkout -- patches/xnu/series`，只追加 `0022-nx741j-8cpu.patch` |
| `trustcache.bundle is not one of the trust caches this board accepts` | 本机 bundle 与 board.toml 允许的 sha256 不一致 | 闸门脚本的 `prepare-local-inputs.sh` 会重建 bundle（sha256 `29dcf050…`），把框架 `unixnu.local.toml` 的 `trust_cache` 指回该 bundle |
| `set UNIXNU_D22AP_ADT` / `set UNIXNU_ROOT_EXTENTS` | payload 的 ADT 后处理需要 iPhone X 产品树与 pinfile JSON | `UNIXNU_D22AP_ADT=/opt/work/ipsw/d22ap.adt`、`UNIXNU_ROOT_EXTENTS=_tmp/nx741j-iosroot-extents-20261122.json` |

产物：

```text
kernel.macho   53,628,928 B   sha256 42246877b6e71304444e1da084be296d021691848495c24555ab20631205e242
payload.img    64 MiB         sha256 04bb38070a5c47a759c97e2db128b6a58231a1113e39a90d5629ea39125683ac
```

`scripts/build-and-test.sh` 三个标记全部通过：

```text
PASS  UNIXNU: BootEntry
PASS  MARK #29
PASS  QEMU: EBS ok, entering the kernel
qemu gate passed: the payload reaches ExitBootServices and the kernel entry
```

注意：这次只把 `MAX_CPUS` 改成 8，**ADT 仍是单核描述**（没有传 `ADT_SMP`/`ADT_AMP`），所以
"8 核同时在线"仍未上机。`build-payload.sh` 的 `ADT_SMP=1` 需要配合 AMP 补丁和真机证据；
`ADT_AMP=1` 在缺补丁时会让内核启动失败，默认都不开。

下一步：用这个 `kernel.macho` 通过 `proven-loader/build-payload.sh` 重建 boot_a 的 SWEETXNU payload，
打包 boot_a 后走 9008 写入；真机起来后再讨论 `ADT_SMP` 与 AMP 补丁的开关顺序。

### boot_a 重建与写入（2026-12-06 02:46–02:49）

```text
payload    out/proven-route/build-8cpu/payload.bin    53,722,880 B  sha256 3ef751f9…c0958c
boot img   out/proven-route/build-8cpu/loader-boot.img 53,776,384 B sha256 6def539e…02c3bf
QEMU       run-proven-loader-qemu.sh：loader → 内核入口，PC 落在 0xfffffff007403000
写入       9008 program boot_a 13129 扇区 + readback 逐字节一致（verify: match）
回滚       out/proven-route/boota-rollback-797e894d.img（旧 boot_a，sha256 797e894d…）
```

`qemu_loader.py` 同时修了一个 harness 问题：新内核没有旧的 `_iso_font` VA 时不再抛
`VA … not in payload`，而是跳过帧缓冲文字解码，继续用寄存器/串口证明交棒。
