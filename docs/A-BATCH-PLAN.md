# A 批剩余两项：执行规格（下轮直接照做）

前提事实（勿重复摸索）：

- 驱动源码的**唯一真源**是 `package/sweet-ufs/sweet_ufs.c`；改完必须同步到
  `tree/bsd/dev/sweet_ufs.c` 与 `tree/.cache/xnu-work/bsd/dev/sweet_ufs.c`，
  否则内核编译用的还是旧代码（`install-sweet-ufs.py` 只在 prepare 阶段跑）。
- 构建：`./unixnu build kernel -j 16`；载荷 + QEMU：
  `BOOT_OUT=out/proven-route/build-8cpu-c4 EVIDENCE=out/proven-route/qemu-<tag>` 配
  `KERNEL=/opt/work/nx741j-build/UniXNU/out/nx741j/ios-16.7.16-20H392/nx741j/kernel/kernel.macho`
  跑 `scripts/run-proven-loader-qemu.sh`（不传 KERNEL 会退回 k39 镜像，字体解码会失败）。
- QEMU 里 UFS 走到 step 7 就会失败（无 apps-smmu、无控制器），这是**预期基线**：
  `step 5 smmu bypass -> 6`、`host not ready (hce 0x0 hcs 0x0)`。
- 真机刷机：`wsl\flash-boota-9008.ps1 -Img <img>`；9008 常驻时加 `-SkipSahara -SkipConfigure`。

---

## 任务 1：内核态 UFS 基准 + native-ufs-wait 接线（纯离线）

### 1.1 常量与状态

```c
#define BENCH_CHUNK      (64u * 1024u)      /* 与 BOUNCE_SIZE(64 KiB) 对齐 */
#define BENCH_READS      16u
#define BENCH_BIG_BLOCKS 256u               /* 1 MiB，按 BENCH_CHUNK 分块 */

struct sweet_ufs_bench_result {
    uint64_t read_bytes, read_us;
    uint64_t write_bytes, write_us;
    int      read_error, write_error;
};
```

### 1.2 函数

```c
/* 顺序读：从 su.first_block 起 BENCH_READS 个 BENCH_CHUNK。 */
static int ufs_bench_read(struct sweet_ufs_bench_result *r);

/* 顺序写：仅当 su.writable 为真时执行；写入同一段（基准会覆盖该段数据，
 * 因此默认只读，写基准必须显式带 benchrw=1）。 */
static int ufs_bench_write(struct sweet_ufs_bench_result *r);

/* 打印：SWEET UFS BENCH read <MiB/s> (<n> KiB in <us> us), write <MiB/s> ...,
 *       errors read=%d write=%d */
static void ufs_bench_report(const struct sweet_ufs_bench_result *r);
```

- 计时用 `mach_absolute_time()`，换算用 `absolutetime_to_nanoseconds()`。
- 读基准必须走 `ufs_read_blocks()`（走 DMA bounce，和真实 I/O 同路径）。
- 除零保护：`us == 0` 时按 `<= 0` 输出。

### 1.3 触发

在 `sweet_ufs_init()` 末尾（`su.ready = true;` 之后、`return 0;` 之前）：

```c
int bench = 0;
if (PE_parse_boot_argn("bench", &bench, sizeof(bench)) && bench) {
    struct sweet_ufs_bench_result r = { 0 };
    int rw = 0;
    PE_parse_boot_argn("benchrw", &rw, sizeof(rw));
    ufs_bench_read(&r);
    if (rw) {
        ufs_bench_write(&r);
    }
    ufs_bench_report(&r);
}
```

### 1.4 native-ufs-wait 接线

现状：`ufs_device_active()` 里对 UIC/链路状态的轮询没有超时上限。

改动：

```c
/* 有界等待设备就绪；返回 0 就绪、ETIMEDOUT 超时、其他为底层错误。 */
int sweet_ufs_wait_ready(unsigned timeout_ms);
```

- 内部以 5 ms 步进轮询，累计超过 `timeout_ms` 打印
  `SWEET UFS: native-ufs-wait timeout after <n> polls, HCS=%08x IS=%08x` 并返回 `ETIMEDOUT`；
- `ufs_device_active()` 改为调用它（默认 `timeout_ms = 2000`，可用 `ufswait=` 覆盖）；
- `NativeUfs.cpp` 侧已有 `native_ufs_wait` 相关调用点时，改为弱引用
  `extern int sweet_ufs_wait_ready(unsigned) __attribute__((weak));`，不存在时退回原逻辑。

### 1.5 验证

1. `./unixnu build kernel -j 16` → 记录 `== kernel: <path> sha256 <hex>`；
2. `build-8cpu-full.sh`（`EXTRA` 追加 `bench=1`）→ QEMU；
3. 期望：`step 1..7` 与基线一致（QEMU 无控制器，bench 不会执行到），
   `fb.txt` 仍 168 行、`SWEET UFS` 12 行左右；若 `grep -c 'SWEET UFS'` 明显变少说明改动破坏了启动；
4. 真机刷入（带 `bench=1`）→ 屏幕出现 `SWEET UFS BENCH read ...`，记录数值即为 UFS 吞吐基线；
5. 把 QEMU 证据目录与真机数值写进 `docs/B-BATCH-8CPU-DIAG-2026-12-06.md`。

---

## 任务 2：日志写入器只读判定（需一次刷机）

### 2.1 目标

用**一次刷机**判定：根卷是否只读、`ufs_write_log_blocks()` 到底返回什么。不依赖屏幕文字、不依赖 9008 读日志。

### 2.2 编码（复用现有 `sweet_fb_signal()` 横幅）

`SweetFramebuffer.cpp` 已导出 `sweet_fb_signal(unsigned stage, unsigned colour)`：画 `stage` 条白条 + 底色。
用"条数 = 状态码"编码：

| 条数 | 含义 | 底色 |
|---|---|---|
| 1 | `sweet_ufs_init` 成功 | 白 |
| 2 | `su.writable == 1`（卷可写） | 绿 `0xff00ff00` |
| 3 | `su.writable == 0`（只读） | 红 `0xff0000ff` |
| 4 | `ufs_write_log_blocks()` 首次返回 0（写成功） | 青 `0xffffff00` |
| 5 | 首次写返回非 0（写失败） | 黄 `0xff00ffff` |
| 6 | `sweet_ufs_flush_ring()` 已实际执行过一次 | 洋红 `0xffff00ff` |

实现：

```c
/* 在 flush_ring 里，首次写完成后记录结果码并画横幅。 */
static int log_write_status = -1;   /* -1 未尝试, 0 成功, >0 失败码 */

void sweet_ufs_log_status_banner(void)
{
    if (log_write_status == 0) {
        sweet_fb_signal(4, 0xffffff00u);
    } else if (log_write_status > 0) {
        sweet_fb_signal(5, 0xff00ffffu);
    } else if (su.writable) {
        sweet_fb_signal(2, 0xff00ff00u);
    } else {
        sweet_fb_signal(3, 0xff0000ffu);
    }
}
```

- `ufs_write_log_blocks()` 返回后把结果写入 `log_write_status`；
- `sweet_ufs_flush_ring()` 每次调用末尾调用 `sweet_ufs_log_status_banner()`；
- 为避免日志线程每 3 秒重画导致闪烁，只在状态变化时画（记录上次值）。

### 2.3 验证

1. 刷入带 `bench=1` 的镜像（顺便验证任务 1）；
2. 启动 60 秒后**拍一张照片**（用户可拍照时）或直接看顶部色带：
   - 绿 + 2 条 → 卷可写，问题在别处（继续查 write path）；
   - 红 + 3 条 → 卷只读，需要放宽挂载（`rootrw=1` 已传但可能被 vfs 覆盖）；
   - 青 + 4 条 → 写入成功但读取侧地址不对（回到 LBA 换算）；
   - 黄 + 5 条 → 写被拒/失败，把 `log_write_status` 的具体错误码加进横幅条数（+ 值）；
3. 结论写入 `docs/ROUTE-A-STATUS-2026-12-06.md` 的"日志持久化写入器"行。

---

## 顺序与依赖

1. 先做任务 1（完全离线，不占用 9008），产出 UFS 基准数值 + wait 超时行为；
2. 再做任务 2，与任务 1 合成**同一个镜像**刷一次机，一次拿到两项结论；
3. 两项都完成后，A 批仅剩"package.sh 模板一致性"（本机两仓库均无该文件，判定为 N/A，检查器 `scripts/check-package-templates.py` 已就位）。
