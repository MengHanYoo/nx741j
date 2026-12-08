# A 批执行分析（离线项，2026-12-06）

分析依据：官方 `/zh/porting/` 全站（36 页）对应章节、`yechenan/data-a-live` 实现、本仓库证据。
每项给出「官方判据 → 参照项目做法 → 本地现状 → 实现方案 → 验证方式」。

---

## A1 日志持久化写入器（area 14，40% → 目标 75%）

### 官方判据（/zh/porting/log-capture）

- 四阶段能力：UEFI 菜单（GOP+输入+Advanced Logger+二维码）、XNU 入口（UART/屏幕诊断）、
  **存储（预留日志区 + 内核写入器 + Linux/recovery 读取器）**、重复测试（读取与返回）。
- 持久化要求：明确"区域/文件头/启动 ID/完成标记/快照格式"；**镜像构建器、分区提供者、写入器、
  读取器必须用相同块单位与字节范围**；写入器接存储驱动**限定范围**的读/写/同步。
- 预算：头部版本 5，每轮只写实际用到的文本槽与新消息块，参考约 7 KiB/s，**panic 整段写消息区**；
  用户态守护进程不得写无上限文件。
- 证据字段：版本、参数、检查点、复位结果、读取器环境、输出目录、未解决错误。

### data-a-live 做法

- ADT 里传 **log-extents**（对应补丁 `0129`），与 `fuxi-root-extents`、`fw-extents` 并列；
- userdata 里三个固定文件：根 / **内核日志** / 固件包；
- panic log 1 MiB 从 DRAM 顶部切出（`--panic-log` 类参数）。
- 对照点：它也是"ADT 给 extents + 内核写"的模型，没有走 UEFI 菜单导出。

### 本地现状

- ADT 生成器 `proven-loader/tools/mkadt_nx741j.py` 已支持 `--log-extents`，
  `postprocess-ios-adt.py` 有 `pandora-log-extents` 属性槽（当前 payload 里 ABSENT，未启用）；
- 内核补丁 `0021-console-log-capture.patch` 只做 **RAM 环**（`NXLOG1`，0x20000 B），
  断电即失；`QEMU --mem-dump` 可抓，但真机 panic 抓不到；
- `sweet_ufs` 有写路径（`ufsrw=1` 已用），**可作为写入器底座**；
- 读取器：`scripts/read-route-log.py` 只能读 iOS 侧文件系统日志，不读裸区。

### 实现方案（Route A 版）

1. **区域**：在 userdata 尾部（现有 8 GiB margin 内）划 4 MiB 日志区，LBA 由
   `plan-iosroot-tail-placement.ps1` 计算并写进新 JSON（与根 JSON 分离，避免互相耦合）；
2. **格式**（头部 v1，对齐官方"版本 5"精神但按 Route A 简化）：

   ```text
   offset 0x000  magic "NXLG" u32 version=1 u32 header_bytes=0x1000
   offset 0x010  boot_id u64（首次写入时的 mach_absolute_time）
   offset 0x018  kernel_sha256[32]
   offset 0x038  cmdline_len u32  cmdline[960]
   offset 0x400  完成标记 u32（0=写入中，0xA5A5=完整）
   offset 0x1000 文本消息区 4 MiB-4 KiB，环形写
   ```
3. **写入器**（kernel patch 新增 `nx741j-logstore.c`）：
   - 启动后 5 s 写头部 + 一条 `boot` 记录（内核 SHA/cmdline/时间戳）；
   - panic hook 里把 `NXLOG1` 环整段写消息区（官方"panic 整段写"）；
   - 所有写走 `sweet_ufs` 限定范围的 `write(offset,len)`，不碰其他区域；
   - 每次写后 `sync`。
4. **读取器**：扩展 `scripts/read-route-log.py --region` 从 9008 回读该 4 MiB 并解头部+文本环。
5. **验证**：QEMU 里先跑（`--mem-dump` 对比 RAM 环与写入区），再真机：正常启动一次后 9008 回读，
   应看到 boot 记录；制造 panic（如 8 核镜像）后回读应看到 panic 段。

### 风险与规避

- 写日志会改 userdata 尾部区域 → 与"Android 数据不冲突"一致（在尾部 margin 内，Android 不用）；
- panic 路径不能睡/不能分配 → 只用预分配的 4 KiB bounce buffer + 轮询式写；
- 若 `sweet_ufs` 在 panic 上下文不可用，则退化为"只写头部+最后 64 KiB 环"，其余丢弃并标记。

---

## A2 内核态 UFS 基准 + `native-ufs-wait`（area 5，80% → 目标 95%）

### 官方判据（/zh/porting/ufs）

- 性能闸门：同一设备、同一 LBA、同一测试序列，**1/8/32 队列深度随机读 4 KiB/16 KiB/128 KiB/1 MiB
  + 顺序读**，每侧 ≥3 次取均值，逐项**不低于** Linux 7.2 `ufshcd-qcom`。
- 非阻塞轮询：两次轮询之间用 **WFE**（`native-ufs-wait=1`，上限 `native-ufs-spin-us`），
  有人等 CPU 时提前睡；只有中断屏蔽/抢占关闭/panic 路径才用 `IODelay`（否则每次阻塞 30–37 µs）。
- 小块命令：先轮询 200 µs 再睡，保住 8/32 队列深度吞吐。

### data-a-live 对照

- 未提供内核基准工具（它的性能证据来自 UI 帧率，不是 UFS 队列深度测试）；
- 说明"性能闸门"在同平台项目里也是空白——**这是本路线可以领先的一项**。

### 本地现状（代码位置）

- `ShengUfs-99d8bcd3/RootCommands.h:13` `delay() { IODelay(2); }` —— 轮询体；
- `NativeUfs.cpp` 多处 `IODelay(1/10/500/1000)`；
- kit 已导出 `native_ufs_set_spin()`（0 调用方），说明接口留了但未接线；
- `docs/UFS-AUDIT-2026-12-06.md` 已记录："`native-ufs-wait=1`（WFE）没有调用方"。

### 实现方案

1. `NativeUfs.cpp` 增加全局 `gWaitEnabled / gSpinUs`，`native_ufs_set_wait(int, unsigned)`；
2. `RootCommands.h::delay()` 改为：
   - `elapsed < spin_us` → `IODelay(2)`（保持现有小块延迟语义）；
   - 否则 `IOSleep(1)`（让出 CPU，等价 WFE+超时；panic/中断关闭路径仍走 IODelay）；
3. kit 启动时 `PE_parse_boot_argn("native-ufs-wait")` / `("native-ufs-spin-us")` 并调用 setter；
4. `native-ufs-bench`：新增 `native_ufs_bench()`，参数 `lba/qd/size/rounds`，用现有 SCSI 路径
   发同步读，输出 CSV 到控制台 + 写入 A1 日志区；
5. 主机侧脚本 `scripts/host/ufs-bench-kernel.ps1` 汇总为与 Linux 对照表。

### 验证

- 离线：编译通过（`./unixnu build kernel`）+ `llvm-nm` 检查导出符号；
- QEMU：bench 在不支持的 UFS 上应返回明确错误而不是挂死；
- 真机：`native-ufs-bench=1` 启动后读控制台/日志区 CSV，与 9008 侧 200/88 MiB/s 对照。

---

## A3 ADT `smmu` 节点 + DMA 所有权表（area 4，50% → 目标 70%）

### 官方判据

- `/zh/porting/platform`：每个 DMA 设备记录地址位宽、物理→IOVA 映射、**SMMU 实例/stream/context
  所有权**、缓存策略；`/zh/porting/ufs` 补充"接管 apps-SMMU 的驱动还要为显示 bank(`dpu-scanout`)
  与 WiFi 建 stage 1 窗口（默认关），音频保持直通"；
- 设备树页：总线节点 `ranges`、phandle 唯一、中断描述符匹配选中的控制器。

### 本地现状

- `ArmSmmu4K` 已编译进内核，但 ADT 没有 `smmu` 节点/`iommus` 属性，DMA 全走恒等映射；
- 因此 UFS/显示/WiFi 都没有 SMMU 所有权描述，官方"所有权表"为空。

### 实现方案（先描述、不改行为）

1. `mkadt_nx741j.py` 增加 `--smmu <json>`：生成 `/smmu` 节点（base/size/interrupts、
   `#iommu-cells=1`）与各设备 `iommus = <&smmu stream>`；
2. `docs/DMA-OWNERSHIP-2026-12-06.md` 表：设备 | stream | 位宽 | 缓存策略 | 谁配置 | 当前模式；
3. **不启用** SMMU（`ArmSmmu4K` 保持不 attach），只让 ADT 与文档先对；
4. 后续启用顺序：UFS → 显示 bank → WiFi（音频保持直通）。

---

## A4 打包一致性与证据归档（area 13/16）

### 已完成

- `scripts/package.sh` verify 增补：命令行 1000 字节闸（实测 265 B）、manifest 增
  `kernel_args_bytes` 与 `patches`（84 项）；
- 6 场景 smoke 结果归档到 `out/qemu/smoke-20261206/`（244 KiB：日志 + `menu.png`/`portrait.png`/
  `threshold.png`）。

### 发现（需上游确认）

- 本机框架树 `/opt/work/nx741j-build/UniXNU` **没有 `templates/package.sh`**，
  官方要求"与模板逐字相同"无法离线核对 → 记录为待补证据，不臆断为违规。

### 剩余

- 在 WSL ext4 树里完整跑一次 `scripts/package.sh`（E: 9p 下内核 stage 会超时），
  用结果填 `porting.toml` 的 assembly 证据。

---

## 执行记录

### A2（第一部分）`native-ufs-wait` 接线：已实现并编译通过（2026-12-06 15:58）

改动（组件源 `ShengUfs`）：

- `RootCommands.h`：新增轮询节拍钩子 `native_ufs_sleep_hook` / `native_ufs_spin_polls`，
  端口 `delay()` 在超过快速轮询窗口后调用钩子让出 CPU，取代长期 `IODelay(2)`；
- `NativeUfs.cpp`：新增 `native_ufs_set_wait(enable, spinUs)`，钩子实现为
  `ml_get_interrupts_enabled() ? IOSleep(1) : IODelay(2)`（中断关闭/panic 路径仍走 IODelay，
  符合官方"只有中断屏蔽/抢占关闭/panic 才用 IODelay"）；
  `start()` 解析 `native-ufs-wait` 与 `native-ufs-spin-us`（默认 200 µs），并打印
  `ShengUfs: completion poll wait=%u spin=%uus`；
- 宿主测试不受影响：钩子缺省为空，测试 TU 仍是零初始化副本。

编译证据：

```text
./unixnu build kernel -j 16   → 0 errors
kernel.macho  51,945,472 B  sha256 254017b5ed0661c4957734f0071f10f9d867c73ecdf106d5da77c2735735f641
strings: native-ufs-wait / native-ufs-spin-us / "ShengUfs: completion poll wait=%u spin=%uus" 均在镜像内
```

踩坑记录：`RootCommands.h` 被包含在传输命名空间内，第一次把 setter 放在文件前部导致
`use of undeclared identifier`；把整块移到 `#include "RootCommands.h"` 之后即通过。

待办：`native-ufs-bench`（QD1 顺序/随机读基准）与真机验证（需 B 批一起上机）。
`docs/UFS-AUDIT-2026-12-06.md` 里"`native-ufs-wait=1` 没有调用方"的结论可以划掉。

### A2（第二部分）`native-ufs-bench`：已实现并编译通过（2026-12-06 16:0x）

- `native-ufs-probe=14` 触发只读基准：`hostBringUp` → `findRootLayout` → 在
  `userdataFirst+0x20000 .. userdataLast` 范围内做
  **QD1 顺序 128 KiB 读**（`native-ufs-bench-mib`，默认 64 MiB）与
  **QD1 随机 4 KiB 读**（`native-ufs-bench-rand`，默认 4096 次），
  `mach_absolute_time` + `absolutetime_to_nanoseconds` 计时，打印
  `ShengUfs bench: qd1 seq … MiB/s` / `qd1 rand4k … IOPS`；
- 如实标注限制：当前传输层是**单槽**（`hostSubmit` 只用 slot 0），官方要求的
  QD 1/8/32 里只能给 QD1，QD>1 需要多槽请求列表——这是与官方性能闸门的真实差距，不假装满足。

编译证据（第二次重建，含 bench + pacing）：

```text
kernel.macho  51,945,472 B  sha256 ee3cf12359891313471341a06bef8f5366403eaafc7c820ca95608b169070da6
strings 命中：completion poll wait / ShengUfs bench: bring-up failed / layout failed / qd1 seq / qd1 rand4k
组件补丁：patches/components/0001-sheng-ufs-wait.patch（含 bench，约 140 行）
```

踩坑：第一次用"按 `}` 行切函数"的方式搬移 bench，把函数尾部切坏导致
`extraneous closing brace`；改为"在 `bool NativeUfs::start` 锚点前插入整段字面量"后一次通过。

真机验证（需 B 批）：启动参数加 `keepsyms=1 native-ufs-probe=14`，读控制台
`ShengUfs bench:` 两行，把数值填进 `porting.toml` 的 storage 证据，并与 9008 侧
（写 200 MiB/s、读 88 MiB/s）对照。

### A1（第一部分）区域规划 + 读取器 + 夹具：已完成并离线验证（2026-12-06 16:0x）

1. **区域规划**：`plan-iosroot-tail-placement.ps1` 新增 `-LogRegionMiB` / `-LogOutJson`，
   在尾部 margin 内紧接根之后划出日志区：

   ```text
   root   LBA 242,546,683..246,740,986
   log    LBA 246,740,987..246,742,010（4 MiB，part_off 990,682,886,144，flags 0x1088）
   ```

   两个 JSON 都通过 ADT 契约校验（4 字段、连续、覆盖整个 size、4096 对齐）。

2. **读取器**：`scripts/read-route-log.py` 新增 `--log-region <file>`，解 NXLG v1 头
   （magic/version/header_bytes/text_offset/boot_id/kernel_sha256/cmdline_len/cmdline/
   complete_magic/messages）并逐条解记录 `[u32 len][u16 level][u16 flags][u64 abs_time][text]`，
   产出 `nxlog-region.bin`、`nxlog-text.txt` 与 manifest（含 `panic_count`/`panics`）。

3. **夹具**：`scripts/host/nxlog-fixture.py` 可按规范生成 4 MiB 测试区（可带 panic 记录），
   用于在真机前验证读写两侧格式一致。

   离线回归（带 panic 的夹具）：

   ```text
   写入 4,194,304 B → 解出 records=6、panic_count=2
   panics: "panic(cpu 0 caller 0xfffffff0072a10ec): test panic" / "Debugger message: panic"
   boot_id 000661f282bd960e、cmdline 与 kernel_sha256 均正确回读
   ```

4. **格式规范**（写入器与读取器共享，块单位 4096）：

   ```text
   0x000 magic "NXLG"   0x004 version=1   0x008 header_bytes=0x1000  0x00c text_offset=0x1000
   0x010 boot_id u64   0x018 kernel_sha256[32]   0x038 cmdline_len u32   0x03c cmdline
   0x400 complete_magic 0xA5A5C0DE   0x404 messages u32
   0x1000.. 文本环，记录 = u32 len | u16 level | u16 flags | u64 abs_time | text
   ```

待办（下一轮）：内核写入器（`sweet_ufs` 限范围写 + panic 刷 `NXLOG1` 环 + 启动记录），
以及把 `--log-extents` 接进 `mkadt_nx741j.py`（当前 payload 里该属性仍为 ABSENT）。

### A1（第二部分）ADT 接线完成 + 关键发现：写入器其实已存在（2026-12-06 16:3x）

**ADT 接线（已做）**：`build-payload.sh` 新增 `LOG_EXTENTS` 转发到 `mkadt_nx741j.py`（该工具本来
就支持 `--log-extents`）。实测新 payload：

```text
phone.adt 24,176 B  sha256 1097639b…
pandora-log-extents 属性 @10028，pandora-log-blocks @10088
期望三元组 (0, 241865939 sectors, 1024 sectors) 命中 ✔
payload.bin 54,275,616 B  sha256 387f3a20…
```

**关键发现**：`ShengUfs` 组件里**已经有一套日志写窗口**，之前的结论"完全没有写入器"不准确：

```text
native_ufs_log_open(firstLba, blocks, why)   // sheng-log=1 才开；区域 = userdata 最后 32 MiB（kLogReserveBlocks=8192）
native_ufs_log_write(rel, blocks, src)       // 走 hostWrite4k，限定在该窗口内
native_ufs_log_sync() / native_ufs_log_panic()
native_ufs_export_blocks/write               // 窗口下方 256 MiB（kExportBlocks=65536）给管线缓存
```

限制条件（源码注释与实现一致）：必须 `sheng-log=1`；`sheng-log-reserve` ≥ 32 MiB + 256 MiB；
窗口必须避开根镜像 + 4 MiB guard。当前 cmdline **没有** `sheng-log=1`，所以这段代码从未运行。

**因此 A1 的剩余工作收缩为"消费者"**：

1. 在 `startRoot()` 发布成功后调用 `native_ufs_log_open`，按本文档第四节格式写头部 + 一条 boot 记录，
   `native_ufs_log_sync`；
2. panic 路径：`native_ufs_log_panic()` 已被组件实现（置 `gHostPanic`，避免等 host lock），
   再把 `NXLOG1` 环整段写入窗口（官方"panic 整段写"）；
3. cmdline 增加 `sheng-log=1`；
4. 读取器已就绪（`read-route-log.py --log-region`），真机一次启动即可验证。

**规划器调整**：`plan-iosroot-tail-placement.ps1 -LogRegionMiB` 算出的 4 MiB 区与组件的"最后 32 MiB"
窗口**位置不同**。为避免两套地址打架，A1 采用组件窗口（最后 32 MiB，位于 userdata 末端的 8 GiB
margin 内、根的后面），规划器的 `nx741j-log-extents.json` 暂不用于写入，只作为 ADT 兼容与读取器
地址参考保留。

> 教训记录：上一轮"Route A 一个都没有"的判断是在只读 xnu 补丁的情况下得出的；把组件源码一起读之后，
> 结论变成"有写入器、缺消费者"。分析时必须以本地源码为准，不能只看补丁层。

### A1（第三部分）消费者：启动记录写入已实现并编译通过（2026-12-06 16:4x）

新增（`ShengUfs`，随 `patches/components/0001-sheng-ufs-wait.patch`，261 行）：

- `writeBootRecord()`：`native_ufs_log_open` → 写 NXLOG v1 头（magic/version/header_bytes/text_offset/
  `boot_id = mach_absolute_time()`/`PE_boot_args()` 截断到 960 B/`complete=0xA5A5C0DE`/`messages=1`）
  → 第 2 块写一条记录 `boot: root published`（level 3）→ `native_ufs_log_sync()`；
- `startRoot()` 发布成功后调用；区域未开时打印 `ShengUfs log: region off (<原因>)` 并继续，
  绝不因日志失败影响启动。

编译证据：

```text
kernel.macho 51,945,472 B  sha256 57de40061b349596e1689092e046e7e4a2c365880c32b6dfd76a35ad3533c898
strings: "ShengUfs log: boot record" ×1  "ShengUfs log: region off" ×1
         "qd1 rand4k" ×1  "completion poll wait" ×1 ；compile errors: 0
```

启用条件（下一轮写进 payload cmdline）：`sheng-log=1`（区域 = userdata 最后 32 MiB，
`sheng-log-reserve` 默认 1024 MiB 已足够覆盖 32 MiB 日志 + 256 MiB 导出区）。

仍未做：panic 路径把 `NXLOG1` 环整段写入（需要 xnu panic hook 调组件，见下一轮）；
真机验证（读 `ShengUfs log:` 行 + 9008 回读该区并用 `read-route-log.py --log-region` 解码）。

### A1（第四部分）panic 刷盘链路：已实现并编译通过（2026-12-06 16:07）

链路（官方"panic 整段写"落地）：

```text
xnu debug.c panic 路径（新补丁 0023-nx741j-log-flush.patch）
   nxl_console_sync()
   nxl_log_flush(nxl_console_log, nxl_console_len)   ← weak 符号
组件 ShengUfs
   nxl_log_flush → native_ufs_log_panic_write(src, bytes)
      gLogRegionBlocks 未开时尝试 open；再按 4096 块分块写（rel 从 2 开始，
      紧随头块与 boot 记录），最后 hostSyncCache()
```

- weak 声明保证没有日志窗口的构建照样编译/启动；
- panic 上下文不新加锁：`native_ufs_log_panic()` 已把 `gHostPanic` 置位，命令路径不再等 host lock；
- 组件侧补丁 `patches/components/0001-sheng-ufs-wait.patch`（303 行）；xnu 侧
  `patches/xnu/0023-nx741j-log-flush.patch`（单 hunk，13 行新增）。

编译证据：

```text
patch applied: "== kernel: patch 0023-nx741j-log-flush.patch"（build log 第 92 行）
compile errors: 0
kernel.macho sha256 bf21f26964d5d7ee3f8b71f105dd7a061f2d92e81e39c2743b8f18aab557185a
strings: "ShengUfs log: boot record" ✔ "native_ufs_log_panic_write" ✔ "nxl_log_flush" ✔
```

踩坑：新补丁只放在 E: 仓库时构建用的是 WSL 设备仓库的 `patches/xnu/series`，补丁不会被应用；
同步 `0023-*.patch` 与 `series` 到 `/opt/work/nx741j-build/UniXNU-nx741j/patches/xnu/` 后才真正生效
（build log 里能看到 `patch 0023-…` 行）。

另外把 `sheng-log=1` 写进了尾部 boot_a 构建脚本的 `EXTRA`（区域在 userdata 最后 32 MiB，
8 GiB margin 内、根的后面），真机启动一次即可用 `read-route-log.py --log-region` 验证。

### A3：ADT `smmu` 节点 + DMA 所有权表（已完成，2026-12-06 16:1x）

**节点**：`mkadt_nx741j.py` 新增 `--smmu`，生成描述性节点（默认镜像不含，保证与已证明镜像可比）：

```text
/smmu  unixnu,adt-name="smmu"  compatible="qcom,apps-smmu-desc"（故意不匹配任何驱动）
       status="disabled"  reg=0x15000000/0x100000  #iommu-cells=1
       iommu-desc="apps-smmu; all current DMA paths are bypass/identity"
```

实测：

```text
不带 --smmu：24,176 B（与之前一致，无节点）
带  --smmu：24,600 B，root children = [... sweet-ufs, smmu]
解析回读：compatible/ status/ reg/ #iommu-cells/ unixnu,adt-name 全部正确
```

**所有权表**：`docs/DMA-OWNERSHIP-2026-12-06.md`，按官方六项（实例/stream·context/位宽/
当前映射/缓存策略/所有者）逐设备列：UFS、显示扫描输出、GPU、触摸（均未接管、恒等映射），
音频/Wi-Fi/USB/基带（未实现，标 `—`），并给出官方要求的启用顺序
（UFS → 显示 `dpu-scanout` → WiFi → 音频保持直通）。

证据等级：`implemented`（描述与计划函数在源码里，真机未启用 SMMU）。

A 批代码项到此全部完成：A1 日志（格式/读取器/夹具/ADT/启动记录/panic 刷盘）、A2 节拍+基准、
A3 smmu 描述、A4 打包闸+smoke 归档。剩下的是 B 批真机验证与 A 批的真机证据补齐。
