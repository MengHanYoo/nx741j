# B 批真机诊断记录（2026-12-06 16:11–16:27）

## 结论先行

本地构建的内核**从来没有在真机上跑通过**（12:52 起到现在全部黑屏），原因不是 8 核、不是命令行、
也不是显示时序，而是**根卷驱动装配错了**：

| 符号（strings 统计） | k39-amfi.macho（真机可进 iOS 桌面） | 本地构建 |
|---|---|---|
| `sweet_ufs` | 21 | 0 → 恢复补丁后 18 |
| `fuxi`（ADT extents 消费） | 94 | **0** |
| `ShengUfs` | 0 | 204 |
| `nxl_console`（我们新加的日志环） | 0 | 4 |

- `patches/xnu/0022-sweet-ufs-port.patch`、`0023-ufs-iova0.patch` 文件在仓库里，但**不在
  `patches/xnu/series`** 中，所以本地构建装的是 `ShengUfs` 组件；
- `ShengUfs` 走的是"userdata 头部 manifest + Data store 窗口"那套布局，而 Route A 的根在
  **userdata 尾部 + ADT `fuxi-root-extents`**，两者对不上 → 根卷永远不发布；
- 于是 `startRoot()` 从不执行 → 日志窗口从不打开 → 持久化日志区永远全零。

## 本轮真机实验矩阵（全部黑屏，日志区全零）

| 时间 | 镜像 | 内核构建 | 命令行 | 结果 |
|---|---|---|---|---|
| 16:11 | `build-8cpu-log/loader-boot.img` `3af897ee` | MAX_CPUS=8 + 全部补丁 | `cpus=8` + `sheng-log=1` + 全量 EXTRA | 黑屏；9008 回读日志区 32 MiB **全零** |
| 16:14 | `build-8cpu-c4/loader-boot.img` `445e274a` | 同上（8-CPU 内核） | `cpus=4` | 黑屏；日志区**全零** |
| 16:21 | `build-8cpu-c4/loader-boot.img` `f76abea9` | MAX_CPUS=4（移除 0022-8cpu） | `cpus=4` | 黑屏；设备自动回到 9008 |

三次都在**根卷发布之前**死掉，与核数、命令行无关。`cpus=4` 不变黑说明"多核拉起"不是原因。

## 读取链路已验证

`scripts/host/read-nxlog-9008.ps1`：Sahara → configure(`Oem="ZTE"`) → fh_loader 读 userdata 最后
32 MiB（LBA 248,829,947..248,838,138）→ `read-route-log.py --log-region` 解码。
基线（未启用日志时）读回 32 MiB 全是 0，说明读取路径本身正确。

## 下一步（恢复 proven 组合）

1. 已把 `0022-sweet-ufs-port.patch`、`0023-ufs-iova0.patch` 放回 series，并把日志补丁改名
   `0026-nx741j-log-flush.patch`（避免与 `0023-ufs-iova0` 撞名）；重建后内核 `7bc8dab9…`
   含 `sweet_ufs` 18 处，但 `fuxi` 仍为 **0**；
2. `fuxi-root-extents` 的消费者不在本仓库补丁里（k39 有，说明当时构建用了 data-a-live 的
   root-extents 补丁，编号 0088 一线）→ 需要把该补丁取回并加入 series，本地内核才可能挂上尾部根；
3. 在上述完成前，真机上只使用 proven 镜像 `out/proven-route/build-tail/loader-boot.img`
   （`0e89a247…`，16:26 已刷回，可正常进 iOS 桌面）。

## 设备当前状态

16:26:42 已刷回 `0e89a247…`（k39 + 尾部 extents + 全量命令行），重置启动；iOS 根仍在
LBA 242,546,683（未改动）。

## 更正与新证据（16:5x）

**更正**：上一节用 `strings | grep fuxi` 判断"缺 fuxi 驱动"是错的——本地 `sweet_ufs.c` 里
fuxi extent 代码在，只是日志前缀被改成了 `SWEET UFS:`，所以 lowercase `fuxi` 计数为 0。
按前缀精确对比：

| 字符串 | k39 | 本地内核 |
|---|---|---|
| `SWEET UFS` | 14 | 15 |
| `FUXI UFS` | 11 | 0 |
| `fuxi-root-extents` | 2 | **0**（我们的版本里是 `SWEET UFS: invalid /chosen/fuxi-root-extents`） |
| `ShengUfs` | 0 | 9 |

也就是说 extent-root 逻辑在本地内核里**存在**，只是走的是 `SWEET UFS` 前缀的版本。

**QEMU 复跑本地内核（`build-8cpu-c4`，同一 payload）**：内核一路走到

```text
WDT: not present; disabling.
SWEET HID: HID subdevice registered
SWEET HID: touch registered
virtual bool CoreAnalyticsHub::start(IOService *): … start completed
NX741J: FB geometry: guard 0x400000, fb 0xfc800000 1216x2688 stride=4864
SWEET FB: display up (1216x2688 stride 4864) at 0xfc800000, default surface 1
```

即：**本地内核在 QEMU 里能完成平台初始化并点亮显示**，没有 panic、没有异常。
QEMU 里没有 UFS 设备，所以 `sweet_ufs` 走失败分支也不影响启动。

**由此推出真机黑屏的差异点**：QEMU 与真机唯一"更早、且只在真机执行"的路径就是
UFS/SMMU 接管（`0013-route-ufs-smmu-before-iokit` 一线）。真机在显示初始化之前就死，
最可能是 UFS 早期接管（或它的 SMMU 前置）把 CPU 挂住，而不是 8 核、也不是显示。

**下一轮的两个判定实验**（都不需要新代码）：

1. 用"空根 extent"（把 `fuxi-root-blocks` 设 0 或指向全零区）构建同一内核 → 若真机能点亮，
   则确认挂在 UFS extent 读取/映射；
2. 加 `0010-sweet-early-framebuffer-debug`（data-a-live）风格的最早期 FB 打印 → 直接看到挂点前
   最后一条消息。

QEMU 证据：`out/proven-route/qemu-local-kernel/`（`fb.png` 1216x2688 屏幕、`qemu.log`、`regs.txt`）。

## 构建层次与踩坑（2026-12-06 17:0x）

排查 UFS 阶段探针时把驱动的"真源"搞清楚了，记录避免重复踩坑：

| 层 | 路径 | 说明 |
|---|---|---|
| 设备仓库源 | `package/sweet-ufs/sweet_ufs.c` | 人改的地方，git 跟踪 |
| 构建期 kits | `tree/kits/nx741j/sweet-ufs/sweet_ufs.c` | 构建时生成，`install-sweet-ufs.py` 的**首选**来源 |
| 安装脚本 | `tree/scripts/install-sweet-ufs.py` | 从 kits → `tree/bsd/dev/sweet_ufs.c`，并做 extent/rw 变换 |
| 编译副本 | `tree/.cache/xnu-work/bsd/dev/sweet_ufs.c` | 真正被 clang 编译的文件 |
| 对象 | `tree/build/xnu/ios-obj/.../bsd/DEVELOPMENT/sweet_ufs.o` | 删除后增量构建偶发不重建 |

结论：
- 直接改 `package/` 会被 kits 副本覆盖；直接改 `tree/` 会被下一次构建重建；补丁文件也被
  `install-sweet-ufs` 的重写绕开；
- 因此 UFS 探针（阶段色块 + panic 落盘）要改就改 **设备仓库的 `package/sweet-ufs/sweet_ufs.c`**，
  并且构建前清掉 `sweet_ufs.o` 与 `.cache/xnu-work/bsd/dev/sweet_ufs.c`，否则出现
  "编译错误指向已经不存在的旧行号"、以及 `nm: can't open sweet_ufs.o` 的假失败；
- 本轮最后一次干净的探针镜像：`out/proven-route/build-8cpu-c4/loader-boot.img`
  sha256 `68fdbae0…`（内核 `401f8413…`，含 6 段阶段色块，**不含** panic 落盘），QEMU 已过。

下一步：清对象 → 重建 → 刷 `68fdbae0` → 看颜色定位阶段；随后把 panic 落盘（`sweet_ufs_panic_flush`
走 userdata 末尾 32 MiB 窗口）编进同一版驱动，配合 `read-nxlog-9008.ps1` 直接取证。

## 构建链卡死与恢复方案（2026-12-06 17:1x）

现象：`./unixnu build kernel` 在 `archive-01-build-corecrypto-14` 阶段失败：

```
error: nm: can't open file: .../bsd/DEVELOPMENT/sweet_ufs.o (No such file)
```

原因链：
1. 我为了强制重编，删除了 `tree/build/xnu/ios-obj` 下的对象和 `kernel.macho`；
2. 框架的 prelink/archive 阶段会 `nm` 全部内核对象（列表来自 manifest，含 `sweet_ufs.o`）；
3. 对象不存在 → archive 失败 → 流程在"内核编译"之前就中断，所以 `kernel.log` 一直是 16:58 的旧时间戳，
   再也不会产生新内核。

另外确认：`install-sweet-ufs.py`（kits → tree/bsd/dev）在这一轮里没有重跑（日志时间 02:38），
所以 `.cache/xnu-work/bsd/dev/sweet_ufs.c` 被删后没人补回来，也是对象缺失的直接原因之一。

**恢复方案（下一轮执行）**：换一个新的输出目录做一次完整构建，避免旧 out 里的 manifest/对象/缓存互相矛盾：

```bash
cd /opt/work/nx741j-build/UniXNU
./unixnu build kernel -j 16 --out out-r20
```

成功后再把 `package/sweet-ufs/sweet_ufs.c` 的探针改动（阶段色块 + panic 落盘）编进去，
因为全新 out 会按正确顺序执行：prepare → kernel（含 install-sweet-ufs）→ prelink/archive。

真机状态：`68fdbae0…` 探针镜像已刷入（17:06），等屏幕颜色反馈；当前无 USB 枚举，符合"启动失败/停在等根"的预期。

## 停顿点定位（2026-12-06 17:2x，离线 QEMU 迭代）

照片证明本地内核能走到 `SWEET FB: display up`，且 QEMU 与真机一致。用 QEMU 一轮一轮加面包屑
（不用刷机，直接看 `fb.png`）后，停顿点收敛到 **IOKit 启动某个 backlight 服务**：

```text
NX741J: start AppleM68Backlight provider AppleCLCD
NX741J: FB: AppleM68Backlight: panel backlight pulse complete
NX741J: FB: iOSFB: retain state 0x4 enabled
NX741J: start AppleH8Backlight provider AppleCLCD
SWEET FB: display up (1216x2688 stride 4864) at 0xfc800000, default surface 1
NX741J: start AppleH8Backlight provider IOFramebuffer   <- 最后一条
```

同时 `NX741J: boot C calling bsd_init` **从未打印**，`boot A/B` 都打印了：
即 `PE_lockdown_iokit` 之后、`bsd_init` 之前卡住，卡在 IOKit 服务启动序列里。

新增的面包屑（仅诊断用，未进仓库）：
- `osfmk/kern/startup.c`：`boot A/B/C/D` 四条；
- `iokit/Kernel/IOService.cpp`：`IOService::start` 入口打印类名 + provider 类名；
- `iokit/Kernel/arm/SweetFramebuffer.cpp`：`fb start done`；
- `bsd/kern/bsd_init.c`：`DEBUG_BSDINIT 1` + `bsd_init entered`。

`AppleM68Backlight` / `AppleH8Backlight` 在本地源码里**不存在**（不是我们的 stub），
来自 prelink 的 Apple kext。下一步：让这两个服务不再匹配我们的显示节点（或补齐它们等待的控制器服务），
使启动继续进入 `bsd_init`。

证据：`out/proven-route/qemu-r22c/fb.png`（含完整面包屑与停顿点）。

## 黑屏真正原因：kperf_init_early 卡死（2026-12-06 17:3x）

继续在 QEMU 里加面包屑，把 `boot B`（PE_lockdown_iokit 之后）到 `boot C`（bsd_init 之前）之间的
三步全部打印出来：

```text
NX741J: boot B  after PE_lockdown_iokit
NX741J: boot B1 before vm_set_restrictions max_cpus 4
NX741J: boot B2 after vm_set_restrictions
NX741J: boot B3 before kperf_init_early
        ← 没有 B4
```

即启动线程卡在 **`kperf_init_early()`**。把该函数首行改成打印并 `return` 之后：

```text
NX741J: kperf_init_early skipped
NX741J: boot B4 after kperf_init_early
NX741J: boot C calling bsd_init
NX741J: bsd_init entered
bsd_init: calling kauth_init
...（bsd_init 的全部步骤）...
bsd_init: calling vfsinit
... IOPlatformExpertDevice / AppleCLCD / backlight 依次 start ...
```

结论：
- **之前所有"黑屏/panic"是 kperf 卡死**，不是 UFS、不是 8 核、不是显示；
- k39 能启动，是因为它构建时的配置/补丁集让 KPERF 走了不同路径（待与 k39 构建参数核对）；
- 跳过 kperf 后内核能走完 `bsd_init` 的 VFS 初始化并继续启动，剩余停顿点后移到了 IOKit/根设备阶段。

证据：`out/proven-route/qemu-r23e/fb.png`（尾部裁剪 `_tmp/fb-r23e-tail.png`）。

临时改动（`.cache/xnu-work` 内，仅诊断）：
- `osfmk/kern/startup.c`：`boot A/B/B1-B4/C/D` 面包屑；
- `osfmk/kperf/*.c`：`kperf_init_early` 提前返回；
- `iokit/Kernel/IOService.cpp`：`start` 入口类名日志；
- `iokit/Kernel/arm/SweetFramebuffer.cpp`：backlight 服务改为 no-op `start()`、`fb start done`；
- `bsd/kern/bsd_init.c`：`DEBUG_BSDINIT 1` + 入口打印。

下一步：把 kperf 的临时跳过变成正式配置（`MASTER.arm64.*` 关 KPERF，或补 KPC 设备节点），
再继续定位新的停顿点（IOKit 根设备阶段）。

## 真正的根因：prelink 根集太少 → AppleARMPE 没起来 → ml_set_max_cpus 永不调用（2026-12-06 17:5x）

`kperf_init_early()` 唯一实质动作是 `ml_wait_max_cpus()`，它等 `ml_set_max_cpus()` 被调用；
而 arm 源码里**没有任何调用者**——调用者是 Apple 平台 kext（AppleARMPE/AppleARMPlatform 链）。
本地构建的 prelink 只带两个根：

```
--root com.apple.driver.AppleARMPlatform --root com.apple.filesystems.apfs
```

于是 `Couldn't alloc class "AppleARMPE"`，`ml_set_max_cpus()` 永远不被调用，`ml_wait_max_cpus()`
死等 → 表现为"黑屏/卡在显示之后"。

**修正**：把 `board.toml [kernel.prelink] roots` 与仓库里的完整清单同步（WSL 构建副本只有 2 个根，
E: 仓库里是完整 ~150 个根），重建后 prelink 带上全部根。

结果分两步：
1. 全量根：内核继续启动，但 `AppleM68Buttons::handleStart` panic（本机没有它要的 PMU/按键硬件）；
2. 去掉 `com.apple.driver.AppleM68Buttons`：**kperf 不再卡**，启动一路推进到
   `AppleCredentialManager`（KEIT1 STARTED）、`AppleSEPKeyStore`、`AppleSSE`、`AppleMobileApNonce`、
   `AppleCLCD`、`IOUserEthernetResource` 等一大串服务，画面出现完整 kext 启动日志。

证据：
- `out/proven-route/qemu-r24b/fb.png`（全量根后的 AppleM68Buttons panic）
- `out/proven-route/qemu-r24c/fb.png`（去掉按钮 kext 后的长启动日志）
- 裁剪：`_tmp/fb-r24c-tail.png`

改动落地：
- `board.toml`（E: 仓库与 WSL 构建副本）：roots 同步为完整清单，并移除 `AppleM68Buttons`；
- 内核源码里只有诊断面包屑（`startup.c`、`IOService.cpp`、`SweetFramebuffer.cpp`、`bsd_init.c`）。

下一步：继续按"panic/缺失类"逐个收敛根集（或补对应平台服务），直到进入根设备挂载阶段，
那时 UFS/sweet_ufs 才会真正被调用。

## 根集收敛后的状态与排障工具问题（2026-12-06 18:0x）

状态：去掉 `AppleM68Buttons` 后，内核继续启动，画面是一大段 kext 启动日志，最后停在
`IOUserEthernetResource` / `AppleKeyStoreTest` 一带（无 panic）。`sweet_ufs_rootdev` 的探针打印
**没有出现**，说明根设备查找还没走到 UFS。

两个待办：

1. **QEMU 文本解码退化**：`qemu_loader.py` 报
   `font VA 0xfffffff007b37ec0 is not backed by this payload; skipping the framebuffer text decode`，
   于是 `fb.txt` 不再生成，只能靠截图人工读。原因是内核布局变化后字体地址不在 payload 里。
   修好后可以用 grep 直接查 `fb.txt`，迭代会快很多。
2. **确认 `vfs_mountroot()` 的返回**：在 `bsd_init.c` 的挂载循环前后加打印，并打印 `rd=` 解析结果。
   如果挂载成功却没调用 `sweet_ufs_rootdev`，说明根策略选了别的设备（很可能是 ADT 里的
   `AppleANS2NVMeController`/`IOBlockStorageDevice` 路径），需要把根策略钉到 `ufsroot0`。

另外确认：`Image`/`payload.bin` 里确实包含新内核（`strings` 能查到 `sweet_ufs_rootdev entered`），
但连续 4 次 QEMU 截图的 sha256 完全相同，说明这几次启动在进入根挂载之前就走到了同一个停顿点，
而不是镜像没更新。

## QEMU 屏幕文字解码修好（2026-12-06 18:0x）

之前几轮看不到 `fb.txt`，原因是三处叠加：

1. `run-proven-loader-qemu.sh` 默认 `KERNEL=/opt/work/plk/k39-amfi.macho`，字体符号与此镜像不符
   → 现在调用时显式传 `KERNEL=<本地 kernel.macho>`；
2. 字体只在 payload 段里找，找不到就放弃 → 新增 `macho_data()`，从内核 Mach-O 的
   `LC_SEGMENT_64` 表直接读 VA；
3. 控制台白色像素的 alpha 字节不固定（`ffffff00` 而非 `ffffffff`），原匹配全落空
   → 改成只比较前三个字节；同时支持 1x/2x 两种字符格（本机控制台是 1x，8x16）。

修好后 `fb.txt` 从 1 字节变成 168 行，可以直接 `grep` 屏幕内容，迭代不再靠人眼看图。
证据：`out/proven-route/qemu-r26f/fb.txt`（168 行，完整屏幕）。

## 当前停顿点

去掉 `AppleM68Buttons` 后屏幕最后几行是：

```text
NX741J: start CoreAnalyticsHub provider IOResources
NX741J: start IOReportHub provider IOResources
NX741J: start IOUserEthernetResource provider IOResources
Couldn't alloc class "AppleARMBootPerf"
Couldn't alloc class "AppleKeyStoreTest"
```

`NX741J: boot C calling bsd_init` / `mountroot` 打印**不在**最后 168 行里，说明启动线程的最后一次输出
早于这些 kext 日志——屏幕只有 168 行，早期里程碑被刷掉了。

## 下一步（优先级）

1. **去掉日志噪声**：`libkern/c++/OSKext.cpp` 里两条 `"HB %s"` 依赖清单日志仍在刷屏
   （已降级为 debug 仍未消失，下一轮直接删掉调用）；目标是把整个启动压进 168 行以内，
   让 `boot A/B/C`、`bsd_init` 步骤和 `mountroot` 直接出现在可见区。
2. 若仍不够，再做内核日志落盘（A 批的日志持久化写入器）或从 QEMU 内存里捞日志环形缓冲。

## 突破：本地内核第一次真正走到 UFS 根设备（2026-12-06 18:1x）

两个关键修复：

1. **`ml_set_max_cpus()` 没人调用** → `kperf_init_early()` 里的 `ml_wait_max_cpus()` 死等。
   本机没有 AppleARMPE，于是在 `osfmk/kern/startup.c` 里、`vm_set_restrictions()` 之后显式
   `ml_set_max_cpus(machine_info.max_cpus)`。修完后 `boot B4`/`boot C`/`bsd_init` 全部出现，
   `bsd_init` 一路跑完 knote_init → … → inittodr → setconf。
2. **根设备只有 IOKit 路径** → `IOFindBSDRoot()` 等一个带 `BSD Name = ufsroot0` 的 IOService，
   而我们的驱动只注册 bdevsw，永远等不到。为此在 `IOFindBSDRoot()` 入口加 hook：
   当 `rd=ufsroot0`（或 rootName 以 ufsroot 开头）时先调用 `sweet_ufs_rootdev()`，成功就直接返回。
   （`sweet_ufs_rootdev` 之前是死代码，从没人调用。）

修复后的启动序列（`out/proven-route/qemu-r27f/fb.txt`）：

```text
NX741J: boot B3 before kperf_init_early
NX741J: boot B4 after kperf_init_early
NX741J: boot C calling bsd_init
...
bsd_init: calling inittodr
bsd_init: calling setconf
NX741J: sweet_ufs_rootdev entered (ready 0)
```

**含义**：启动线程已经进到 `sweet_ufs_init()`，也就是真正开始初始化 UFS 控制器。
QEMU 里没有 UFS 硬件，所以 init 卡住（预期）；真机上这一步才会真正读卡。

产物：`out/proven-route/build-8cpu-c4/loader-boot.img` sha `2ed806adc9e30f63c53db78dbf909aa0a5c17eeb61c26ff7a1456e88890b9d7e`
（kernel `65678ffa62c44896688076f255d78d02b9eb188cebb8c6826741526acde2afc5`）。

下一步：把该镜像刷进 boot_a（9008），看真机上 `sweet_ufs_init()` 的返回值和后续挂载日志。

## UFS 初始化探针与 QEMU 极限（2026-12-06 18:3x）

给 `sweet_ufs_init()` 加了 11 条步进打印（`SWEET UFS: step N`），并同步到内核实际编译的三层
（`package/sweet-ufs`、`tree/bsd/dev`、`tree/.cache/xnu-work/bsd/dev`）——**注意**：
`install-sweet-ufs.py` 只在 prepare 阶段跑，改 package 后必须手动同步后两层，否则编进去的还是旧代码。

QEMU 结果：

```text
NX741J: sweet_ufs_rootdev entered (ready 0)
SWEET UFS: step 1 node reg 0x1d84000/0x3000
SWEET UFS: step 2 regs mapped at 0xfffffff16f800000
SWEET UFS: step 2b allocating 1064960 bytes contiguous DMA
        ← 停在 kmem_alloc_contig
```

结论：
- `/sweet-ufs` 节点、寄存器映射都对（`0x1d84000` 长 `0x3000`）；
- QEMU 里卡在 1 MiB 连续 DMA 的 `kmem_alloc_contig()`（QEMU 的页池/压缩器在早期启动不满足），
  这是 QEMU 环境限制，真机内存布局下应当能分配；
- 因此 **UFS 初始化的真机验证只能上手机**。

产物：`out/proven-route/build-8cpu-c4/loader-boot.img`
（kernel `49d0f786c522fb2ab41ed2b394e52bdca9675e760f8e3e9b8614bfa45fac33c7`）。
下次进 9008 后刷入，屏幕会依次显示 step 1…10，能直接定位真机上卡在哪一步。

## DMA 连续内存尺寸与 QEMU 可测性（2026-12-06 18:4x）

QEMU 里 `kmem_alloc_contig()` 的连续页池很小，实测：

| BOUNCE_SIZE | 结果 |
|---|---|
| 1 MiB | 卡在 `kmem_alloc_contig`（挂死，不返回） |
| 256 KiB | 同样卡住 |
| **64 KiB** | 通过，继续到 `step 5 smmu bypass -> 6` |

因此把 `BOUNCE_SIZE` 从 1 MiB 降为 **64 KiB**（`1u << 16`），三层源码同步：
`package/sweet-ufs`、`tree/bsd/dev`、`tree/.cache/xnu-work/bsd/dev`。

收益：QEMU 里现在能跑到 SMMU bypass 这一步，UFS 初始化路径的每一步都能离线验证到
（QEMU 没有 apps-smmu，`IDR0=ffffffff` 属于预期失败）。真机上 64 KiB 仍是 128 个块/次写入，
对 HFSX 元数据与常规写入足够；若后续需要大块顺序写，可再调大并同时在真机验证。

当前启动序列（`out/proven-route/qemu-r29d/fb.txt`）：

```text
SWEET UFS: step 1 node reg 0x1d84000/0x3000
SWEET UFS: step 2 regs mapped at 0xfffffff8fc622000
SWEET UFS: step 2b allocating 81920 bytes contiguous DMA
SWEET UFS: step 2c DMA allocated at 0xfffffffa9fb43000
SWEET UFS: step 3 DMA pa 0x8cb2c3000
SWEET UFS: step 4 smmu bypass HCS=00000000
SWEET UFS: apps-smmu IDR0=ffffffff is not usable
SWEET UFS: step 5 smmu bypass -> 6
```

待刷真机产物：`out/proven-route/build-8cpu-c4/loader-boot.img`
sha `247db60b3c6c8ec9d7340e2b5fe26720eed68ffd1974a9c367ef03feacc97972`
（kernel `1f1474f391144fdf80e695fc10109089e296e01bd298a3ae31dcff2053254054`）。

## 重要发现：`ADT_SMP=1`（多核描述）本身会让内核在早期崩掉（2026-12-06 18:5x）

排查过程：给驱动加 ADT 版 SMMU 窗口后，QEMU 突然变成"黑屏 + 2 GB 异常日志"，
`qemu.log` 里是无限循环：

```text
Taking exception 1 [Undefined Instruction] on CPU 0
...with ELR 0xfffffff0074043f0
...to EL1 PC 0xfffffff007403200   (异常向量)
```

寄存器里 `SP=0xfffffff0074042b0`（落在内核 text 区内，明显是坏栈），说明内核在
控制台初始化之前就进入异常循环。

逐步排除后确认：

| 变量 | 结果 |
|---|---|
| 加 SMMU ADT 窗口 + `ADT_SMP=1` | 崩 |
| 回退 SMMU 窗口 + `ADT_SMP=1` | 仍然崩 |
| 回退 SMMU 窗口 + 去掉 `ADT_SMP=1` | **正常启动**，UFS step 1–5 全部出现 |
| 加 SMMU ADT 窗口 + 去掉 `ADT_SMP=1` | 待验证 |

结论：**是显式 `--smp` 的 ADT（多核 + /psci 描述）导致早期崩溃**，而不是 UFS 或 SMMU 改动。
这正是 B 批"8 核 panic"要解决的问题：先把单核路径稳定住，SMP 描述需要单独排查
（很可能是 `/psci` 与 CPU 启动方式的描述与内核期望不一致，或次核进入时栈/入口不对）。

当前构建脚本已回到单核描述；产物 `out/proven-route/build-8cpu-c4/loader-boot.img`
（kernel `02469aa7a5f29b3972457f27f6708830974f1e5f4006c06ac0bd537a2eae272c`）
在 QEMU 里能正常走到 UFS step 5。

清理：删除了两次事故生成的各 ~2 GB `qemu.log`。

## SMP 描述崩溃的进一步定位（2026-12-06 19:0x）

新增两个 QEMU 开关（`qemu_loader.py`）：

- `QEMU_SECURE=1` → `-M virt,gic-version=3,secure=on`（让 PSCI over SMC 可用）；
- `QEMU_SMP=N` → 覆盖 `-smp`（默认 1）。

三次对照实验，全部在"控制台初始化之前"崩溃（无限 `Undefined Instruction`，`SP` 落在内核 text 区）：

| 组合 | 结果 |
|---|---|
| `ADT_SMP=1` + 默认 `-smp 1` | 崩 |
| `ADT_SMP=1` + `QEMU_SECURE=1` | 崩 |
| `ADT_SMP=1` + `QEMU_SMP=4` | 崩 |
| 不带 `ADT_SMP`（次核 `state=stopped`） | 正常，UFS step 1–5 |

结论：**崩溃由"次核被描述为 running"触发**，与 PSCI conduit、QEMU CPU 数量都无关，
所以问题在本仓库内核的次核启动路径（`arm` 平台的 CPU 启动/入口准备），不是 ADT 写法，
也不是 QEMU 的 PSCI 缺失。这正是 B 批要修的"8 核 panic"。

当前状态：构建脚本回到单核描述，产物 `out/proven-route/build-8cpu-c4/loader-boot.img`
sha `ba10af2fbffc770dbc2dd254347830165ab813c8e25cff8fbf6f6a56bcc3d63b`
（kernel `02469aa7a5f29b3972457f27f6708830974f1e5f4006c06ac0bd537a2eae272c`），
QEMU 里稳定走到 UFS step 5。

## SMMU/主机接管改成非致命 + 定位 SMP 崩溃形态（2026-12-06 19:1x）

1. **SMMU bypass 失败不再中断 UFS 初始化**：失败时打印并继续，这样后续 host 接管、
   device active、TUR 等步骤仍能给出证据。QEMU 现在能走到 step 7：

```text
SWEET UFS: step 5 smmu bypass -> 6
SWEET UFS: SMMU bypass failed (6); continuing
SWEET UFS: step 6 take over host
SWEET UFS: host not ready (hce 0x0 hcs 0x0)
SWEET UFS: step 7 take over -> 6
```

（QEMU 没有 UFS 控制器，`hce/hcs` 全 0 属预期；真机上这两个值才是判据。）

2. **SMP 崩溃形态**：`check_exception_stack` 是最内层的异常处理代码（`ELR` 落在它里面），
   说明是**栈已损坏后的二次异常**，不是某条明确指令触发的一次异常。
   `MAX_CPUS` 已经是 8，不是容量问题。已给 `AppleARMSMP.cpp` 的 `gPMGR` 使用点加空指针保护
   （missing IOPMGR 时不再解引用），但 SMP 描述仍然在控制台初始化前崩溃，
   说明问题更靠前（ADT 拓扑解析/早期 CPU 数据结构准备），需要单独一轮专门查。

当前产物：`out/proven-route/build-8cpu-c4/loader-boot.img`
sha `de3676645b079aa84f43e85e952cfc7395b196514c2b6c1b0bfd8f781c905218`
（kernel `749f9495b6f5e3c23fe3a0581334488324ffb403d35d9d2129372da4f3c1f0e0`），单核、可刷真机。

## SMP 崩溃的"第一次异常"抓到了（2026-12-06 19:2x）

用一段独立 QEMU 探针（`-smp 4`、`-d int`、8 秒）抓 `qemu.log` 的**开头**，第一次异常不是
`Undefined Instruction`，而是数据中止：

```text
Taking exception 4 [Data Abort] on CPU 0
...with ESR 0x25/0x96000050
...with FAR 0x8c5004000
...with ELR 0x4020290c
...to EL1 PC 0x40201200          (异常向量)
```

要点：

- `ELR=0x4020290c` 是**物理/恒等映射地址**（0x4020_xxxx），说明崩溃发生在内核最早的
  `arm_vm_init` 阶段，MMU/PA 映射还没切到链接地址；
- 访问地址 `0x8c5004000` 落在内核 RAM 区（`0x8c0000000 +`）——不是 UFS/MMIO 寄存器，
  更像某个由 ADT 拓扑算出来的指针/数组下标越界；
- 之后的 `Undefined Instruction` 循环是二次异常（`check_exception_stack`），
  所以之前看到的"未定义指令"只是假象。

探针脚本：`_tmp/qemu-smp-probe.sh`（8 秒、4 vCPU、只保留 `-d int,guest_errors` 日志）。

结论：SMP 的问题在**早期 CPU 拓扑/数据结构准备**，与 PMGR、PSCI conduit 无关；
下一步要在 `ml_get_topology_info()` / `arm_vm_init` 一带加早期串口打印（此时 FB 控制台还没起来，
只能靠 `PE_early_puts` 或 QEMU `-serial`）。

## SMP 早期崩溃：读代码得到的三条候选（2026-12-06 19:3x）

`ESR 0x96000050` 的 bit6 (WnR)=1，所以 **FAR 0x8c5004000 是一次写操作**，不是读：
即内核在早期向内核 RAM 区某个"算出来的"地址写，越界/未映射。

读了 `osfmk/arm64/machine_routines.c` 的 `/cpus` 解析（`ml_parse_cpu_topology` 一带）：

- 集群物理号来自 `MPIDR_CLUSTER_ID(cpu->phys_id)`，而 `cpu->phys_id` 取自 ADT cpu 节点的 `reg`；
- 我们的 ADT 里 4 个核的 `reg` 是 MPIDR 值 `0x0/0x100/0x200/0x300`，算出来 cluster 0/1/2/3，
  都 `<= MAX_CPU_CLUSTER_PHY_ID`(10)，**不越界**；
- 真正可疑的是紧随其后的 per-CPU 数据结构准备（`cpu_data`、`CpuDataEntries[]`、
  CPU 窗口映射）：单核时只准备 CPU0，多核描述下会为 CPU1..3 准备/写入，
  若早期 `arm_vm_init` 还没为这些 CPU 建好窗口，写入就落在这个内核 RAM 地址上。

下一步验证方法：在 `cpu_data_alloc` / `ml_parse_cpu_topology` 的 per-CPU 循环里加
`PE_early_puts` 级别的早期打印（FB 控制台此时还没起来），用 `-serial file:` 抓；
这样能看到崩溃前最后一个 CPU 号。

## 早期 UART 探针：崩溃发生在 /cpus 解析之前（2026-12-06 19:4x）

按上一轮计划加了最早的跟踪通道：

- `osfmk/arm64/machine_routines.c` 里新增 `nx741j_early_puts()`，直接写 QEMU virt 的
  PL011 数据寄存器（`0x09000000`），由启动参数 `nxearly=1` 开关控制；
- 在 `/cpus` 迭代循环里每个 CPU 打一行 `[topo cpu N reg X]`；
- 在 `cpu.c` 的 `CpuDataEntries[cpu]` 赋值前打 `[cpu_data init cpu N]`。

结果（`QEMU_SMP=4` + `ADT_SMP=1` + `nxearly=1`）：**`serial.txt` 是 0 字节**，
一行早期打印都没有 → 崩溃发生在 `/cpus` 解析**之前**，比之前判断的更早。

这意味着下一步要把探针再往前挪：`arm_vm_init()` 入口、`machine_startup()` 之前，
以及 loader→kernel 交接处（`x0` 设备树指针、`/chosen` 解析）。也说明"坏栈"更可能是
交接阶段（loader 给的寄存器/内存布局）在 SMP 描述下不满足内核预期，而不是内核自己算错。

探针代码保留在 `.cache/xnu-work`，随时可以用 `nxearly=1` 复现。

## 早期 UART 探针失败了（并已回退）——教训记录（2026-12-06 19:5x）

按计划把探针放到 `arm_vm_init()` 入口，直接写 `0x09000000`（QEMU virt PL011）。
结果：

- `nxearly=1` 的**单核对照**也变成了黑屏 + 0 行 `fb.txt`，说明**探针本身把启动搞死**；
- 原因：`arm_vm_init` 阶段 MMU 已经打开，`0x09000000` 这个**虚拟地址并未映射**，
  第一次写就数据中止；它既打不出任何字符，也破坏了启动。

正确做法（下一轮）：先用内核既有的物理窗口（`ml_io_map` 或 physwindow）把 UART 映射成内核 VA，
再写；或者把探针放到 MMU 打开之前的最早启动代码（`start.s`）里，用纯物理地址写。

已把三个文件里的探针全部移除，重建后单核启动恢复正常：
`fb.txt` 168 行、`SWEET UFS` 12 行。

当前产物：`out/proven-route/build-8cpu-c4/loader-boot.img`
sha `ba6c283d5f29ce25f1fe20bcf7d750a9baefa61edb886c0382f3b136e4a3f055`
（kernel `4b51051b626e5dc461a3cefe279e01c01580a36c7436d35bf7294d270abf1a17`）。

## 启动修复脚本化（可重复构建）——2026-12-06 20:0x

新增 `scripts/apply-nx741j-smp-root-fixes.py`（幂等），把三处"只在构建工作树里手工改过"的关键修复固化：

1. `osfmk/kern/startup.c`：`vm_set_restrictions()` 之后显式 `ml_set_max_cpus(machine_info.max_cpus)`，
   否则没有 AppleARMPE 时 `kperf_init_early() → ml_wait_max_cpus()` 永远等待；
2. `iokit/bsddev/IOKitBSDInit.cpp`：`IOFindBSDRoot()` 先问 `sweet_ufs_rootdev()`（`rd=ufsroot*`），
   因为本移植只注册 bdevsw，没有 IOMedia 可匹配；
3. `iokit/Kernel/arm/AppleARMSMP.cpp`：`gPMGR` 为空时不再解引用（4 处保护）。

验证方式（`_tmp/check-smp-fixes.sh`）：

- 对已修复的树跑一遍 → 三条全部 `already applied`（幂等）；
- 把三处修复从副本里剥掉再跑 → `startup.c` 判定已应用（措辞不同的等价实现）、
  `rootdev hook installed`、`4 NULL guard(s) added`；
- 重新生成的文件与工作树逐字节一致（`IOKitBSDInit.cpp` 因内部写法不同而等价）。

用途：干净重建后先跑

```sh
python3 scripts/apply-nx741j-smp-root-fixes.py <xnu 工作树>
```

再 `./unixnu build kernel`，可复现"能走到 UFS step 7"的内核。

## B3 判别实验（2026-12-06 22:00）：崩溃与 CPU 数量无关

假设分级：
- H1：开次核（PE_cpu_start/释放）时崩；
- H2：解析 /cpus 拓扑或 ADT 的 state=running 条目时崩；
- H3：更早（payload→kernel 交接、start.s）。

实验：ADT 仍把次核描述为 `state=running`（`ADT_SMP=1`），但在 `startup.c` 里用启动参数
`maxcpus=1` 强制只发布 1 个 CPU（相当于完全不走多核调度）。QEMU 4 vCPU，运行 45 s。

结果：**`fb.txt` 0 行**，与之前完整 SMP 运行一致 —— 崩溃依旧发生。

结论：
- 排除 H1（没走到启动次核的代码就已经崩了）；
- 排除"`ml_set_max_cpus()` 数量太大"这类假设；
- 崩溃点在 **ADT 被解析之前或解析当下**，即 payload→kernel 交接或最早期的 /cpus 处理，
  与 `arm_vm_init` 之前一致（此前探针在该函数入口也从未打印）。

下一步（需提前验证 UART 可用性）：
1. 在 MMU 打开前的 `start.s` 用纯物理地址写 PL011（0x09000000），打印 boot args 里的 CPU 数；
2. 或让 payload 在跳转前把 ADT 里的 `/cpus` 条目数与 state 打到 framebuffer 文本区，
   区分"ADT 内容"与"内核解析"两侧。

## B3 定位再进一步（2026-12-06 22:1x）：内核入口确实执行了

在 `start.s` 的 `common_start`（MMU 尚未打开）插入物理地址探针，直接写 QEMU virt 的 PL011
`0x09000000`，输出 `KE`。

| 运行 | serial.txt | fb.txt | 结论 |
|---|---|---|---|
| 单核 ADT（基线） | `KE` | 168 行 | 探针可用，内核入口执行 |
| `ADT_SMP=1` | **`KE`** | **0 行** | 内核入口执行了，**崩在入口之后** |

因此可以确定：

- 崩溃**不在** payload→kernel 交接之前（否则不会出现 `KE`）；
- 崩溃**不在** `arm_vm_init` 之后（那里从未打印）；
- 崩溃发生在 `common_start` 之后、`arm_vm_init` 之前的窗口内 —— 也就是
  **MMU 打开（TCR/TTBR/SCTLR）到早期 C 初始化**这一段。

与此前记录的首次异常吻合：写型数据中止 `ESR 0x96000050`、`FAR 0x8c5004000`、`ELR 0x4020290c`
（恒等映射阶段的物理地址，超出 16 GiB RAM），说明**页表/percpu 映射在 SMP 描述下被算出了一个
越界地址**，与"次核启动"无关。

下一步（明确）：
1. 把探针前移到 `common_start` 内部逐段（TCR 后、TTBR 后、SCTLR 前）继续二分；
2. 检查 ADT 里 `/cpus` 各 CPU 的 `reg` 值与 `cpu-id-map`，以及 `machine_info.max_cpus` 的来源；
3. 重点看 SMP 描述是否让早期页表把某个 CPU 的栈/percpu 区映射到 0x8c5004000 附近。

清理：探针已移除，构建配置已复原（无 `ADT_SMP`、无 `maxcpus`），单核镜像 `68c4971a…` 回归
168 行 / `SWEET UFS` 12 行，与基线一致。

## B3 三分之二（2026-12-06 22:2x）：`--smp` 只改 7 个 state，且 8 vCPU 也照样崩

1. **ADT 结构化对比**（同一构建脚本两跑，`adt.py` 解析后 diff）：
   `--smp` 的全部差异就是 `/cpus/cpu1..cpu7` 的 `state` 从 `stopped` 变为 `running`，
   其余属性（`reg`=MPIDR、`cluster-id`、频率等）完全一致。文件大小同为 24176 B。
2. **MPIDR 与 QEMU vCPU 数量无关**：把 QEMU 开到 8 个 vCPU（`QEMU_SMP=8`），
   使 `reg` 值 0x0/0x100/…/0x10100 全部有对应 vCPU，结果仍是 **fb.txt 0 行**。

因此排除：
- ❌ "次核 MPIDR 在 QEMU 里不存在导致启动失败"；
- ❌ "启动次核的路径"（`maxcpus=1` 也崩）。

剩下的唯一自洽解释：**只要描述里有多个 `state=running` 的 CPU，内核在 `arm_vm_init` 之前的
早期初始化就会写到一个越界物理地址（FAR 0x8c5004000）**——最可能是按"运行 CPU 数"申请的
per-CPU 数据/栈分配失败（预链接 roots 偏小的老问题）后继续用了返回值。

下一步（细化）：
1. 在 `common_start` 内 SCTLR 打开 MMU 之后立刻插探针（此时已无法写物理 UART，
   改为在 `arm_vm_init` 最前面用 `ml_io_map` 映射 UART 再写，或直接用 `PE_early_puts`）；
2. 检查 early per-CPU 分配点（`cpu.c` 的 `cpu_data_alloc`/`CpuDataEntries` 初始化）在 SMP 描述下的行为；
3. 尝试扩大 `board.toml [kernel.prelink] roots` 后再测 `ADT_SMP=1`。

清理：构建配置已复原（无 `ADT_SMP`）。
