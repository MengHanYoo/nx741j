# 按 data-a-live 的方式推进 NX741J（对照站点要求）

参考实现：yechenan/data-a-live（小米 17 Pro / SM8850，自建 xnu-8796 跑 iPhone X 的 iOS 16.7.16）。
本文把它的可复用做法逐条映射到本仓库，并按 unixnu.com 的完成等级要求标注落点。

## 一、data-a-live 的六个关键做法

| 做法 | 它的实现 | 本仓库对应 | 站点要求出处 |
|---|---|---|---|
| 1. 内核测试走 `fastboot boot`（只在内存里跑），不刷分区 | `tools/boot_ios.sh` + `fastboot boot` | 我们走 9008 写 `boot_a` | /zh/porting/bring-up |
| 2. 存储：把 iOS 根、内核日志、固件包都做成**位置固定的 pinfile** | `tools/pinfile`，三份文件固定在 userdata 尾部 | 只有根文件系统 pinfile；日志区未登记 | /zh/porting/ufs |
| 3. 写盘必须 `ufsrw=1`，且只允许写这些 pinfile 覆盖的块 | `fx_write_allowed` + `ufs_scsi` 过滤层 | 驱动已实现同样的过滤，但**日志区不在允许集合里** → 写日志恒失败 | /zh/porting/ufs |
| 4. 日志：8 MiB `ioslog.img`，启动参数带 `log=1`，测试结束自动回取 | `/data/local/tmp/ioslog.img` + `tools/ios_test.sh` | 有 4 MiB 区域与 9008 读取器，写入器不通 | /zh/porting/log-capture |
| 5. 8 核直接可用（自建内核按 8 核配置编译并描述） | `CONFIG` 与 ADT 都按 8 核 | 我们的 ADT 一开 8 核就早期崩溃（B3） | /zh/porting/steps（CPU 与中断） |
| 6. GPU 用 NativeAdreno + NativeMetal 插件，界面全部由 GPU 合成 | `wsl/` 内自写 GPU 驱动 + Metal 插件 | 未开始 | /zh/porting/gpu |

## 二、按 data-a-live 的做法，我们该改的三处

### 2.1 日志（A8）——照它的 pinfile 方案

1. 把 `nxlog-region.img` 作为**第四个 pinfile** 登记进驱动：在 `fx_write_allowed()` 的允许表里加入
   日志区的 LBA 区间（区间来自 `nx741j-log-extents.json`，与根镜像同源）；
2. `sweet_ufs_flush_ring()` 直接写该区间（现在被 `fx_write_allowed` 拒绝，这才是四次读取全 0 的原因）；
3. 读取器保持 9008，但**在写成功后校验首块魔数**（`NXLG`），与 data-a-live 的 `ioslog.img` 头一致。

预期：A8 从 40% → 100%，并且从此每次启动都能事后取证。

### 2.2 8 核（B3）——照它的"描述与编译一致"做法

data-a-live 的 8 核能跑，前提是**内核按 8 核编译 + ADT 描述 8 核 + 预链接 roots 足够**。
我们已证明崩溃与"次核数量/vCPU"无关，落在 MMU 打开到 `arm_vm_init` 之间的 per-CPU 分配。
按它的做法，先把 `board.toml [kernel.prelink] roots` 扩到与 8 核匹配（per-CPU 数据、栈、IPC 表），
再重测 `ADT_SMP=1`。

### 2.3 测试方式——照它的 `fastboot boot`

它把内核放内存里跑，失败不掉分区、不需要 9008。
我们目前每次验证都要 9008 写 `boot_a` + 手动进 EDL，成本极高（这也是日志问题的放大器）。
若能恢复 `fastboot boot` 通路（`boot_a` 放 shim，payload 从 fastboot 传入），迭代成本会降一个数量级。

## 三、按站点标准重排的下一步

1. **A8**：日志区加入 `fx_write_allowed`（2.1）→ 一次刷机验证，A 批可收尾到 100%；
2. **B3**：扩 prelink roots 后重测 SMP（2.2）；
3. **B11**：日志通了以后立即查 launchd→SpringBoard 的停滞原因；
4. **B5/B6**：显示亮度与触控（站点要求的具体接口已在 `ROUTE-A-GAP-ANALYSIS.md` 第 3.2 节）；
5. C 批暂不动（data-a-live 也基本没做）。
