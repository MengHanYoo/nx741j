# NX741J 移植差距清单（官方文档 × data-a-live × 当前状态）

2026-12-06 23:5x。依据：`unixnu.com/zh/porting` 全站 57 页语料（`_tmp/unixnu-porting-docs/`，逐页原文 + `INDEX.md`）、
`github.com/yechenan/data-a-live`（克隆于 `_tmp/data-a-live`，HEAD `7c779bd`）、以及本机真机证据
（`out/proven-route/device-nxf1`、`device-nxf2`）。

---

## 一、官方流程 vs 当前进度

官方八步（`zh_porting/steps`）：

| # | 官方步骤 | 本机状态 | 证据 |
|---|---|---|---|
| 1 | 收集设备输入（硬件清单，寄存器/分区必须取自目标机） | 基本完成 | `docs/HARDWARE-INVENTORY.md`、`dts/nx741j-hw.dtsi` |
| 2 | 选择共享支持（SoC/组件/OS 版本） | 完成 | `board.toml`、`components.toml` 固定 `ios-16.7.16-20H392` |
| 3 | 创建设备仓库 | 完成（但**有两份**，见偏差 D1） | 待统一 |
| 4 | 解析并检查构建配置 | 完成 | `./unixnu status --json` / `tree` |
| 5 | 准备硬件描述与固件（DTS→ADT + UEFI 集成） | 完成 | `out/proven-route/build-8cpu-c4/phone.adt`（24176 B，smp-described） |
| 6 | 按依赖顺序适配驱动（平台/内存→存储→显示→输入→GPU→…） | **卡在存储→显示之间** | 真机已过 `ArmDTPlatform`、`NativeUfs`、`AppleCLCD` 启动，见下 |
| 7 | 构建并启动（QEMU 闸门→真机） | 进行中 | QEMU 基线 168 行；真机到 IOKit 服务启动尾部 |
| 8 | 完成并发布（`porting.toml` 记录 + 完成等级） | 未开始 | `porting.toml` 未按证据更新 |

结论：**步骤 1–5 已过，步骤 6 进行到"存储已接管、根卷未发布"，步骤 7 反复迭代中，步骤 8 未启动。**

---

## 二、与官方硬性规定的偏差（按严重度）

### D1 设备仓库有两份，构建用的不是文档里写的那份 —— 最高优先级

- 文档/AGENTS.md 指的是 `E:\default-workspace\z80u-collect\repos\UniXNU-nx741j`；
- 实际构建（`./unixnu build kernel`、`scripts/run-proven-loader-qemu.sh` 的 `-D ../UniXNU-nx741j`）用的是
  WSL 里的 `/opt/work/nx741j-build/UniXNU-nx741j`；
- 两份 `board.toml` 已分叉：WSL 版含 `SoftwareAES`/`ShengUfs`/`VirtioMmioBlock`/`VerifiedRoot`，
  E 盘版没有，且多了 `configs/no-native-aes.config` 与不同的 `[ipsw]` 段。
- 后果：改 E 盘的配置**不生效**（本轮已踩：第一次移 DiskImages roots 改在 E 盘，预链接命令里仍然带 `--root com.apple.driver.DiskImages`）。

处置：选定一份为唯一真源（建议 WSL 那份为准，因为产物由它生成），另一份改成符号链接或归档只读；再跑
`python3 scripts/porting-record.py check`。

实测（`python3 scripts/check-device-repo-drift.py --tracked /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j`）：

| 文件 | 状态 |
|---|---|
| `board.toml` | **DIFFERS**（WSL 有 `SoftwareAES`/`ShengUfs`/`VirtioMmioBlock`/`VerifiedRoot`、`build-storage-bringup.py`；E 盘那份没有，但多了 `configs/no-native-aes.config` 与 `[[kernel.prelink.text_literals]]`） |
| `configs/nx741j_defconfig` | **DIFFERS** |
| `porting.toml` | **DIFFERS** |
| `proprietary-files.txt` | **DIFFERS** |
| `feeds.toml` / `unixnu.lock` / `patches/xnu/series` | same |
| `package/sweet-ufs/sweet_ufs.c` | 只在 E 盘仓库存在（驱动的真源，`install-sweet-ufs.py` 从这里取，已验证编进内核的副本 sha 与之一致） |

也就是说：**配置以 WSL 为准、驱动源码以 E 盘为准**，两边都在用，这正是最容易打空的一处。
`scripts/check-device-repo-drift.py` 每次改配置前后各跑一次。

### D2 的补充：官方 root 路径不是"加个启动参数"

读 `drivers/ShengUfs/NativeUfs.cpp` 的 `startRoot()`（行 2476 起）后确认，`native-ufs-root=1` 之后依次要求：

1. `hostBringUp()` —— 官方自带的控制器 bring-up：`IOBufferMemoryDescriptor` 取连续 DMA、
   为 32 位端点单独建 SMMU stage-1 表（`kExtraIova=0x10000000`，L1→L2 2 MiB 块）等，
   与我们 `sweet_ufs` 的实现完全不同；
2. `findRootLayout()` —— 在 **userdata 里找一个 root manifest**，失败即
   `NativeUfs: no valid root manifest in userdata (status %u, magic %08x %08x)`；
3. manifest 通过 `vr_open()` 与 `verified_root_key` 做 **VerifiedRoot 签名校验**（对应 `component:VerifiedRoot`，
   只存在于 WSL 那份 `board.toml`）；
4. 之后才按 windows/GPT CRC 发布 `NativeUfsBlock` 媒体。

也就是说官方 root 模式要求 userdata 里已经有框架自己的 release 布局 + 签名策略，本机目前没有；
data-a-live 走的是 pinfile extents + `rd=ufsroot0` 的另一条路（我们现在的路线）。
判断：**先用官方 `native-ufs-probe=3` 验证"官方控制器代码能否在本机完成一条命令"**，
这一步不依赖 root manifest；能过再谈接入 release 布局。

### 官方 adopt 路线在本机不可用（00:10 真机，镜像 `2bd40667…`）

`rd=none native-ufs-probe=3`（彻底关掉自研钩子）刷入后，真机在第一轮 `NXS 7/8` 期间 panic：

```
panic(cpu 0 caller …): NATIVE_UFS adopt: no usable firmware list base=0 … @NativeUfs.cpp:447
```

`adoptAndRead()` 要求引导程序留下可复用的 request list，而本机 ABL 交出时没有
（`UTRLBA=0`，即主机已停表）。结论：**data-a-live 的 adopt/PANDORA 诊断路线不能照搬**；
必须像 `startRoot()` 的 `hostBringUp()` 那样自建 UTRL/UTRD，也正是 `sweet_ufs` 现在的做法。

顺带确认：`rd=none` 时自研钩子完全不介入（屏上只有 `NXF: gIOBSD wait start`，没有 `SWEET UFS:` 行），
这条 flag 可以当作干净的隔离开关。

### 改用官方 root 模式的"分步自检"（镜像 `f758d035…`）

`native-ufs-root=1 native-ufs-diagnostics=1`：`startRoot()` 第 1 步 `hostBringUp()`
（官方自建 DMA + SMMU stage-1 表）不依赖 manifest，第 2 步 `findRootLayout()` 才会因为
userdata 里没有 UniXNU root manifest 而失败。失败时 `rootDiagnosticFailure()` 会打出一份
结构化报告并 panic（`NativeUfs.cpp:1695`），包含 CAP/VERSION/HCS/HCE、WINDOWS
found/prepared/published、IO reads/failures、publicationPhase。QEMU 侧已验证该报告能正常输出
（`WINDOWS found=0 prepared=0 published=0 bytes=0 policies=0 verify=ffffffff`）。

真机判读方式：

- 报告里 stage 停在 `controller map` / `DMA allocation` / `SMMU…` → 官方 bring-up 的具体失败点；
- 报告走到 `no valid root manifest in userdata` → **官方控制器代码在本机能工作**，那就该把
  `sweet_ufs` 换成官方实现，只补 release 布局，而不是继续修自研驱动。

### 官方 root 模式在真机上的表现（00:13，镜像 `f758d035…`）

启动参数行确认镜像生效：
`args=… rd=none serial=3 cpus=4 native-ufs-root=1 native-ufs-diagnostics=1 sheng-log=1 …`。
屏幕上依次是 `NXF: root probe` → `NXF: gIOBSD wait start` → IOKit 风暴 →
`NXF:2 started ArmDTPlatform ok=1` → 直接跳到 `kext … IOHIDFamily` 加载 →
最后 `Waiting on … ufsroot0`。

**没有任何 `NativeUfs:` 的 IOLog，也没有 `rootDiagnosticFailure()` 的 panic 报告。**
与 `probe=3` 立刻 panic（`NativeUfs.cpp:447`）形成对比：`probe=3` 证明这次 personality 一定能匹配、
`start()` 一定被调用；而 root 模式既没成功也没报错，说明 `hostBringUp()` 要么没被调用，
要么阻塞在内部（DMA/SMMU/链路）没有返回。在加插桩之前无法区分。

结论：官方 root 路径**暂不作为主线**——它现在给出的信息量低于自研驱动；继续用它需要先给
`hostBringUp` 加逐步打印，属于下一轮的工作。

### D2 根卷发现方式偏离官方（官方根本没有 `IOFindBSDRoot` 钩子）

- 官方（`zh_porting/ufs`、`zh_concepts/prelink`、`zh_porting/bring-up`）：
  根由 `ShengUfs`（运行时类 `NativeUfs`）**发布根 IOMedia**，ADT 里 `root_match_volume_uuid` 指卷 UUID，
  启动参数 `native-ufs-root=1`，**全站 0 处 `rd=` / `IOFindBSDRoot` / `setconf`**；
  「根卷匹配失败时内核没有根设备。检查 UUID、窗口偏移和分区容量。」
- 本机：`sweet_ufs.c` 只注册 `bdevsw` + `devfs_make_node("ufsroot0")`，再靠改过的
  `IOFindBSDRoot()` 里加 `sweet_ufs_rootdev()` 弱钩子 + `rd=ufsroot0`。
- 这正是 QEMU 里卡住的位置（`Waiting on … ufsroot0`，因为没有 IOMedia 可匹配）。
- 两条路可选：
  1. **对齐官方**：让 UFS 驱动发布根 `IOMedia`（`instantiateMediaObject` 的 content hint 已有 pinned literal patch），
     去掉钩子与 `rd=`，改 `native-ufs-root=1`；
  2. 保留钩子（真机上钩子已成功返回 `step 8`），只把 QEMU 侧当作"无 UFS 的对照"。

  官方文档不支持路线 2 作为最终形态——`zh_porting/ufs` 的完成条件写的是「根卷挂载并启动用户态」。

### D3 prelink roots 数量级过大，且真凶已验证

- 官方（`zh_concepts/prelink`）：「选择 roots 中的组件及其导入的内核接口」；
  data-a-live 的做法更极端：**只给 `AppleMobileFileIntegrity` 与 `AppleImage4` 保留 IOKit personality**，
  其余原版 kext 只当库用。
- 本机原为 150 个 roots，全部保留 personality → 原版 `DiskImages` 驱动真机启动即挂死（`start IOHDIXController` 之后无输出）。
- 本轮把 `com.apple.driver.DiskImages*`、`AppleDiskImages2`、`IOImageLoader` 移出 roots（142 个）后，
  真机**越过了该停点**，多走了 ~130 行（AMFI、ACM/TRM、APFS/HFS、AppleCLCD 全部启动）。
- 建议：按 data-a-live 的判据继续逐个收窄 roots（先收「有 personality 但没有真实硬件对应」的原版驱动），
  每收一批跑一次 QEMU + 真机。

### D4 日志取证通道缺失

- 官方有 `zh_porting/log-capture`（本轮未展开细读，语料已落盘）；
- data-a-live 用 **USB 串口**："引导程序交出来时 USB 控制器开着、在设备模式、已停，可以直接接手（usb1）"，
  电脑识别 `VID 1209 / PID 316D`，补丁编号 0072–0081、0248–0253；
- 本机现在**只有拍照**，每轮迭代成本高、只能看到最后一屏、且容易发错图。
- 这是当前最值得优先补的基础设施：一次投入，之后每轮省一次人工拍照。

### D5 启动参数超长 + 依赖 `rd=`

官方（`zh_xnu/boot-arguments`）：「合并后的行最多 1000 字节」；data-a-live 实测硬上限 607 字符并专门维护长度。
本机 `EXTRA` 里 `serial=3 cpus=4` 出现两次、`rd=ufsroot0` 两次，已接近上限，属于官方格式约束下的隐患。

### D6 UFS 命令完成的已知坑（与当前卡点直接相关）

官方 `zh_porting/ufs` 的可复用经验，逐条对照我们的 `sweet_ufs.c`：

| 官方经验 | 本机实现 | 判断 |
|---|---|---|
| 只有 UTRD dword0 bit24 置位才置 UTRCS 并产生完成中断 | `utrd->dw0` 已置 `1u<<24` | 一致 |
| 只开 UTRCE，按已清除的 doorbell 位找完成命令 | 轮询 `UTRLDBR & 1`，`REG_IE=0` | 一致 |
| 请求列表项 32 字节，两项共用 64 B 缓存行，必须写合并页或每槽独占缓存行 | `DMA_UTRL` 在 `kmem_alloc_contig` 的普通页里，仅做 `dma_sync` | **风险点** |
| 轮询不要用会阻塞的 IODelay（每次 30–37 µs） | `delay(1)` + 有 `sweet_ufs_wait_gap()` 的 WFE 版本 | 部分符合 |
| 提交有界命令并检查传输/响应/SCSI 状态 | 有 5 s deadline + OCS/response 检查 | 一致 |
| 先把请求列表移到自己的页并确认所有权 | `ufs_take_over_host()` 已写 UTRLRSR/UTRLBA/UTRLBAU 并回读校验 | 一致 |

当前真机停点：`step 8 device active` 之后无 `step 9`，即卡在 `ufs_scsi()` 内部（第一发 `START STOP UNIT` 到 WLUN 0xD0）。

### 本轮对驱动的改动（按时间顺序，都有镜像哈希）

| 镜像 | 内核 | 内容 |
|---|---|---|
| `9638ddb5…` | `15633419…` | `NXF:` setconf/钩子面包屑（证明驱动真被执行） |
| `2186d33b…` | `5a3caebe…` | 移出 DiskImages 家族 roots + `NXF:2 started <class>` 调用点探针；真机多走约 130 行 |
| `768ec084…` | `188f8d5a…` | 门铃探针：`cmd … dbr … rsr …` / `doorbell rung` / `still busy` / `timed out` |
| `e934fd3c…` | `4d969aab…` | 链路状态探针（`DME_GET`）+ 按 lane FSM 决定是否强制 `DME_HIBERNATE_EXIT` |
| `01400872…` | `cddfc6ed…` | 上一条 + AHIT/CNR 读数 + 超时降到 2 s/2e6 次迭代，**卡住也不再吞掉后续启动** |
| `3efd5012…` | `45139505…` | 所有轮询间隔改纯自旋 `ufs_poll_gap()`（`delay(1)` 全部移除）；循环保证退出 |
| `e0afdcf8…` | `ef42341f…` | tg4：响铃前清 `IS`、不强制唤醒、门铃前后读数（真机证明控制器取走请求但不执行） |
| `db06623e…` | `01d217e2…` | tg5：`dc cvac`/`dc civac` 按 VA 维护缓存 + 读 `dw2` 前 invalidate（真机 `dw2` 仍 `0x0f`，排除一致性） |
| `5a92ffa2…` | `8df14dba…` | tg7：SMMU bypass quirk（最后一个 context bank + `CBAR=0x10000` + `CBA2R=1` + `S2CR` TRANSLATE），QEMU 已过，**未上机** |
| `ea8c68f1…` | `41279513…` | tg8：tg7 + **挂载重试上限 2 次**（`NX741J: giving up after 2 mount attempts` 后 panic），QEMU 闸门 PASS |

设计依据：官方 `zh_porting/ufs` 的「轮询不要阻塞」「请求列表项 32 字节、两项共用 64 B 缓存行」，
以及 data-a-live 的 0117（`DME_GET` 链路诊断）与 0118（**无条件** `DME_HIBERNATE_EXIT`，因为
pandora 的引导程序交出来时 link 在 HIBERN8、AHIT=0）。
我们的驱动原先用 `HCS.UPMCRS == 1`（PWR_LOCAL）就跳过唤醒——这是与参考实现唯一的实质差异。

### QEMU 闸门改为可判定

`scripts/check-qemu-evidence.py`：断言必需标记存在、禁止文本（`panic`/`Synchronous Exception`）不出现、
非空行数下限、尾部内容匹配。已双向自检（正例 PASS、反例 FAIL）。

**注意控制台是 168 行回卷缓冲**（2026-12-06 实测：QEMU 输出从 168 行涨到 180 行后，
`fb.txt` 开头的 `NXF: bsd_init pre-setconf` / `root probe` 被挤掉，画面从命令行参数中间开始）。
所以：① 闸门只断言靠近尾部的标记；② 真机取证时最早的行一定看不到，关键打印要放在靠后；
③ 每轮新增打印要有预算，别把要观察的行挤出屏幕。

**取证约定**：驱动每次需要真机证据的改动，`sweet_ufs_init()` 第一行打印一个构建令牌
（当前 `SWEET UFS: bringup tg2 clock-prepare`）。照片里有没有这一行，就能判定它是不是本次刷入的镜像，
不必再从后续输出反推。2026-12-06 23:5x 连续两次收到同一张 23:51 的截图（sha 相同），
令牌就是为这种情况加的。

```sh
python3 scripts/check-qemu-evidence.py out/proven-route/qemu-nxf6/fb.txt \
  --min-lines 150 --expect 'NXF: calling hook' --expect 'NXF: hook returned' \
  --expect 'NXF:2 started AppleCLCD' --tail 'Waiting on' \
  --anti 'panic' --anti 'Synchronous Exception'
```

### 真机证据（23:51，镜像 `01400872…`）

```
SWEET UFS: step 7 take over -> 0
SWEET UFS: link before power: txfsm0=1 txfsm1=1 rxfsm0=1 rxfsm1=1 pwrmode=11 txgear=3 HCS=0000081f IS=00000000
SWEET UFS: PWR_LOCAL but lanes in HIBERN8; forcing hibernate exit
NX741J: start IOPMrootDomain provider ArmDTPlatform      <- 之后没有任何 UFS 输出
```

结论：

1. **M-PHY 四条 lane 全在 HIBERN8**，而 `HCS.UPMCRS` 报 PWR_LOCAL —— 两者不一致，说明"看 UPMCRS 判断链路醒着"
   是错的，data-a-live 的 0117/0118 判断得到证实。`DME_GET` 本身能通（能读出 txfsm/rxfsm/pwrmode/txgear），
   说明 UIC 通路和 `delay()` 都是好的。
2. **卡在 `DME_HIBERNATE_EXIT` 里**：`hibernate exit: …` / `link after power` / `step 8` 全都没出现，
   连 `IS` 轮询都没返回。本文件上一版"卡在 ufs_scsi 门铃"的判断随之作废——那一版根本没走到发命令。
3. 因此怀疑 **UFS PHY 的时钟/电源域没开**：读控制器寄存器只需要 AXI/AHB，而唤醒 M-PHY 需要 symbol clock。
   data-a-live 的链路唤醒能成，是因为它走 `fastboot boot`，引导程序把 PHY 留着；我们走 `boot_a`，
   ZTE 的 ABL 很可能把 UFS PHY 分支门控了。

对应改动（镜像 `15ddd1d9…`，内核 `c7d22c89…`，已刷真机）：新增 `ufs_clocks_prepare()`，
在映射控制器之后、任何链路操作之前：读 GCC（`0x100000 + 0x77000` / `+0x9e000`）的
`GDSCR` 与各分支 `CBCR`，**只对读出来是关的**执行 `PWR_ON` / `enable`，并打印前后值；
随后才做 `DME_GET` 链路探测与按需 `DME_HIBERNATE_EXIT`。

### 时钟假设被实测否掉（00:01，镜像 `64bcff17…`）

```
SWEET UFS: bringup tg2 clock-prepare
SWEET UFS: gcc gdsc=fa22f800 memphy_gdsc=fa222800 axi=00000001 ahb=00000000 unipro=00000000
SWEET UFS: gcc tx0=00000001 rx0=00000001 rx1=00000000 aux=00000000 ice=03c82020 aggre=00000000
SWEET UFS: gcc ahb 00000000 -> 00000001        （其余分支本来就是 1，或写 1 后为 1）
SWEET UFS: link before power: txfsm0=1 txfsm1=1 rxfsm0=1 rxfsm1=1 pwrmode=11 txgear=3 HCS=0000081f IS=00000000
SWEET UFS: PWR_LOCAL but lanes in HIBERN8; forcing hibernate exit
（之后再无 UFS 输出）
```

`gdsc=fa22f800`、`memphy_gdsc=fa222800` 的 bit31 都是 1（PWR_ON），`axi/tx0/rx0/unipro` 本来就是 1。
**UFS PHY 的时钟与电源域本来就是开的**，所以"ABL 把 PHY 门控了"不成立。

### 新假设：卡在 `delay()`，不是卡在硬件（镜像 `3efd5012…`）

- `DME_GET` 能成功**不能**证明 `delay()` 正常：它第一次轮询就拿到 `IS.UCCS`，`delay(1)` 一次都没执行；
- 所有真正卡死的循环（`ufs_scsi` 的门铃等待、`DME_HIBERNATE_EXIT` 的 UIC 等待）恰好都是 `delay(1)` 真的被执行的那种；
- 若 `delay()` 在该上下文不返回（定时器未登记/睡眠非法），循环永远到不了超时分支，于是"没有完成、也没有超时"——
  与两次真机证据完全吻合。

改动：把四处轮询间隔从 `delay(1)` 换成**纯自旋** `ufs_poll_gap()`（volatile 计数 + `yield`，不依赖任何定时器，
可用 `native-ufs-spin-cycles` 调），并把迭代上限放大（UCCS 40 万次、UHXS 80 万次），保证循环一定退出并打印结果。

### tg4：直接检验"控制器到底有没有取走门铃"（镜像 `e0afdcf8…`，内核 `ef42341f…`）

逐字段对照官方 `drivers/ShengUfs/NativeUfs.cpp` 的传输实现后确认：我们的 UTRD/UCD 布局与它**完全一致**
（`ucd[0]=0x01`、`dw0=0x10000000|dir<<25`、`dw2=0x0f`、`ucdba`、`resp=(512>>2)|((512>>2)<<16)`、
`prdt=entries|((1024>>2)<<16)`、PRDT `+12 = len-1`）。差别只有两点，本轮已经补上：

1. 官方在响铃前会 `write32(hc, 0x20, 0xffffffff)`（IS 是写 1 清除），我们之前是完成后再读后再写；
   tg4 改为**响铃前清空 IS**。
2. 官方一次 `cacheClean(16 KiB)` 覆盖整块 DMA，我们按 32 B / UCD 分段 flush；这是后续可跟进项。

同时 tg4 **不再强制 `DME_HIBERNATE_EXIT`**（该调用在本机必卡），改成打印 `lanes HIBERN8/awake, UPMCRS n`
后直接发命令，用 `sweetufs-hibernate=1` 保留强制唤醒做 A/B。判定表：

| 观察 | 结论 |
|---|---|
| `doorbell rung, dbr 00000001` 之后一直 `still busy`，超时时 `dbr=1` | 主机侧没取走描述符（控制器/列表地址问题） |
| `dbr` 变 0 但 `dw2` 仍是 `0x0f` | 设备没应答（链路/设备电源状态问题） |
| 出现 `step 9 device active -> 0` | 命令通了，直接进 GPT/根卷 |

### tg4 真机结果：门铃被取走，但请求从未执行（镜像 `e0afdcf8…`）

```
SWEET UFS: cmd 0x1b lun 0xd0 len 0 dbr 00000000 rsr 00000001 hcs 0000081f ahit 00000000 cnr 00000000
SWEET UFS: doorbell rung, dbr 00000001
SWEET UFS: command 0x1b timed out after 105626 iters … dbr 00000000 is 00000000 hcs 0000081f cnr 0000000? dw2 0000000f
SWEET UFS: device START STOP UNIT ACTIVE: 110
SWEET UFS: step 9 device active -> 110
```

（三次重试同样结果；`110` 是 `ufs_scsi` 返回的错误码。）

**这是本轮最重要的读数**：

1. `dbr` 写下 1 后读回 **1**，随后变成 **0** —— 说明**控制器确实取走了请求**，不是门铃写丢；
2. 但 `IS` 一直是 **0**（没有 `UTRCS`），`UTRD dw2` 仍是初始哨兵 **0x0f** —— 控制器**既没完成、也没写状态**；
3. 结论：控制器取到了一份**它无法执行的描述符**（或读到了全零），于是既不报错也不完成。

最可能的原因就是**描述符没真正落到内存**：旧代码用的是
`flush_dcache64((addr64_t)(su.dma_pa + off), len, TRUE)`——把**物理地址**交给了 XNU 的 flush 接口。
官方 `ShengUfs` 的做法是按**虚拟地址**自己做 `dc cvac` / `dc civac` + `dsb sy`，既可靠又可观测。

### tg5 修复（镜像 `db06623e…`，内核 `01d217e2…`）

1. 用官方同款原语替换 cache 维护：`dma_clean()`（`dc cvac`）、`dma_clean_invalidate()`（`dc civac`），
   交给控制器前 clean，读回前 clean+invalidate；
2. **超时分支先 invalidate 再读 `dw2`**——之前读到的是自己缓存里的哨兵值，本身就可能误判；
3. 其余保持 tg4（不强制唤醒、响铃前清 `IS`、纯自旋轮询）。

判读：这次若 `dw2` 变成真实 OCS（0=成功，非 0=具体 UTP 错误）或出现 `step 9 -> 0`，就说明是 cache 维护问题；
若 `dw2` 仍是 `0x0f`，则排除描述符一致性，转向"控制器没在执行请求"（UTRLCAP/UMC/列表基址/设备状态）。

### tg5 结果与 tg7 根因假设：SMMU 的 `S2CR=BYPASS` 在这块硬件上是假的

tg5 真机（00:29）与 tg4 完全一致：`dw2` 仍是 `0x0f`、`IS` 仍是 0 —— **cache 维护被排除**。

回头读官方 `drivers/ShengUfs/SmmuTakeover.h`（2026-10-17 bring-up 记录）才看到关键一句：

> "after hand-off apps_smmu has sCR0 = 0x002f0406 (USFCFG=1, unmatched streams fault),
> no stream-match entry for the UFS host (ID 0x60), **a TYPE=BYPASS S2CR reads back as FAULT**,
> and sCR0 writes are ignored. Linux … meets exactly this: it reserves the LAST context bank,
> writes SCTLR=0 and CBAR.TYPE=S1_TRANS_S2_BYPASS there, and maps a bypass stream as
> S2CR TYPE=TRANSLATE with CBNDX = that bank."

我们的 `ufs_smmu_bypass()` 正是写 `S2CR = 0x1`（TYPE=BYPASS）并"读回 0x1 就认为成功"——
而真机上这个 0x1 是**假通过**：流仍然 fault。控制器取走门铃后既不能读描述符、也不能写回状态，
与 tg4/tg5 的现象（`dbr` 清零、无 `UTRCS`、`OCS` 保持 `0x0f`）完全吻合。

**tg7（镜像 `5a92ffa2…`，内核 `8df14dba…`）** 按官方/Linux 的做法重写：

1. `UFS_SMMU_SIZE` 从 `0x1000` 改成 `0xd0000`（原来根本映射不到 context bank 寄存器）；
2. 保留**最后一个** context bank：`SCTLR=0`、`CBAR.TYPE=S1_TRANS_S2_BYPASS(0x10000)`、`CBA2R=1`(VA64)；
3. 流映射改用 **S2CR TYPE=TRANSLATE + CBNDX=bank**，先写 S2CR 再写 SMR；
4. 每一步都读回校验，失败时报出具体寄存器值（`cbar/cba2r/sctlr/smr/s2cr`），不再"假通过"；
5. 打印 SMMU 几何（`IDR0/IDR1/IDR2`、`groups/banks/pages`）。

判读：若 `SMMU bypass via bank N` 打印出来后出现 `step 9 -> 0` 或 `dw2` 变成真实 OCS，
根因即确认；若它返回 `bank already used`/`readback` 错误，那串数值就是下一个线索。
本轮已加门铃探针（`cmd … dbr … rsr …` / `doorbell rung` / `still busy` / `timed out after N iters`），等真机照片判定。

### tg8：让一次失败只占一屏（镜像 `ea8c68f1…`，内核 `41279513…`）

`bsd_init` 的挂载循环是无上限的，失败一次就重刷六十多行，而控制台只有 168 行回卷缓冲，
所以 `SWEET UFS:` 的判定行往往在下一轮就被顶掉，拍照经常拍不到关键结论。

`scripts/apply-nx741j-rootprobe-markers.py` 现在同时给 `bsd/kern/bsd_init.c` 打上重试上限
（幂等，支持 `--revert`）：

```c
if (++nx741j_mount_attempts >= 2) {
        printf("NX741J: giving up after %d mount attempts (errno = %d)\n", ...);
        panic("NX741J: no root after %d attempts, errno %d", ...);
}
```

QEMU 闸门仍然 PASS（QEMU 里 `vfs_mountroot` 停在 `IOFindBSDRoot` 的等待上，永远到不了上限，
所以 `Waiting on` 尾部标记不受影响）。


### tg10 真机结果（22:36）：**UFS 命令已通，阻塞点转移到根卷内容**

镜象 c00ed89c…，内核 2f3eee74…。单屏判定行：

`
SWEET UFS: hibernate exit -> 0, lanes 7 -> 7, UPMCRS 1, HCS=0000081f IS=00000800
SWEET UFS: verdict takeover=0 link=0 lanes 7->7 upmcrs=1 smmu=0
SWEET UFS: cmd 0x02 lun 0x00 len 4096 ... doorbell rung -> got lun 0 / partition ...
NXF: hook returned 0 dev 33554432
mountroot failed err 19 (x2) -> NX741J: giving up after 2 mount attempts (errno 19)
`

解读：

- hibernate exit -> 0 且 IS bit11 (UHXS) = 1：UIC 唤醒成功、PWR_LOCAL；
- smmu=0：**SMMU bypass quirk 真的成功了**（tg7 的改法成立）；
- cmd 0x02（READ(10)）之后出现分区读数：**SCSI 命令完成、GPT 解析成功**；
  之前 tg4/tg5 的命令不完成不再复现；
- lanes 7->7 说明 M-PHY 的 FSM 属性在唤醒后仍报 HIBERN8（读回值不可靠，属观察项，不再是判据）；
- 剩下的 err 19 (ENODEV) 来自 fs_mountroot 遍历完所有文件系统后无人认领——因为**根镜像内容已经不在了**。

根因（内容侧，非驱动侧）：_tmp/nx741j-iosroot-extents-tail.json 把 17,179,869,184 B 的根镜像钉在
userdata 尾部 LBA 242,546,683 .. 246,740,986（4,194,304 扇区，16 GiB）。2026-12-07 21:39 用
make_f2fs 重建 userdata 时该区间被整段 discard，钉住的镜像随之消失，
d=ufsroot0 读到的是
F2FS 空白区。

结论：**存储驱动层已打通**；下一步要把根镜像放到一个不会被 Android 文件系统覆盖的位置。


### 2026-12-07 22:45 存储策略变更：根镜像迁到独立分区 iosroot

tg10 证明驱动层可用之后，剩下的是根镜像没有合法住所。两个 LUN 尾部都没有空闲
（LUN0 lternate_lba=248838143 即末尾，LUN4 只有 4 GiB），于是从 userdata 尾部切出 16 GiB：

| 项 | 变更前 | 变更后 |
|---|---|---|
| userdata | 4875048 .. 248838138（930.65 GiB） | 4875048 .. 244643834（914.65 GiB） |
| iosroot | — | 244643835 .. 248838138（4,194,304 扇区 = 16 GiB，GPT 槽位 12） |

实施记录：

1. EDL 读原始主 GPT 40 扇区（lun0-gpt-current.bin，CRC 校验通过）；
2. 改 userdata 的 last_lba、在空槽新增 iosroot（类型用 Basic Data），重算条目 CRC 与**92 字节头 CRC**
   （第一次算成了整扇区 4096 字节，被自己的校验脚本发现后修正）；
3. 写主 GPT（LBA 0，3 扇区）与备份 GPT（entries@248838142，header@248838143），回读校验两条 CRC 均 True；
4. 写 iosroot-GOLDEN.img（16 GiB，sha 359c2991…）到 LBA 244643835，63 秒完成（约 272 MB/s），
   写入后 -NoVerify 以省时间，分区首扇区另做抽样校验；
5. payload 改为 ufsroot=iosroot（整分区直出，不再依赖 /chosen/fuxi-root-extents 钉位表），
   镜像 246b0861…，QEMU 闸门 PASS。

回滚材料：_tmp/android-restore/lun0-gpt-current.bin（原 40 扇区）+ gpt-change.json（新旧 LBA 记录）。


### 2026-12-07 22:50 根卷 ENODEV 的真正原因：内核里没有 HFS/APFS

iosroot 分区建好、ufsroot=iosroot 生效后（镜像 246b0861…），驱动正确找到并发布了该分区
（on LUN 0: first block 0x…, 16384 MiB, read-only），但 fs_mountroot 仍返回 err 19。

排查：

1. iosroot-GOLDEN.img 的卷头在偏移 1024 处是 **HX（HFSX）**，不是 APFS；
2. 内核的 sd/vfs/vfs_conf.c 里注册的 vfs 只有 **devfs / nullfs / bindfs / mockfs / routefs**；
3. 源码树里 **sd/hfs 目录整个不存在**（预链接 roots 收敛时被移出，连同 APFS）。

所以 fs_mountroot 遍历完所有 vfs 无人认领任何 HFSX 卷，最后一个 vfs 的错误就是 ENODEV。
**这不是 UFS 的问题，也不是根镜像位置的问题，是内核缺少文件系统驱动。**

修复材料：/opt/work/run2/bt/xnu/bsd/sweet_hfs（Apple OSS HFS 的适配版，2.7 MB，含
sweet_hfs_compat.h、TargetConditionals.h），接入方式与那份树里的
sd/conf/files（40 条 optional sweet_hfs）和 sd/conf/Makefile.template
（SWEET_HFS_OBJS + -include sweet_hfs_compat.h 的每对象 CFLAGS）一致。

另注：驱动在一次启动里会跑两遍探测（sd_init 的两次挂载尝试），第一遍成功找到 iosroot
（16 GiB，只读），第二遍报 
o GPT partition named iosroot——说明**第二次 GPT 读取不稳定**，
属于待查项（可能是 bounce 缓冲的失效范围不足），当前不影响主结论。


### 2026-12-07 23:27 阶段 6 打通：HFSX 根卷挂载成功

`NX741J PANIC ECHO` 抓到的消息是：

```
rootvp not authenticated after mounting
```

这句话只会在 `vfs_mountroot()` **返回成功之后**执行（`bsd/kern/bsd_init.c` 的 sealedness 检查），
所以 HFSX 根卷**已经挂载成功**，UFS -> GPT -> HFSX -> mount 这条链完整打通。

阻塞点是 iOS 的根卷鉴权：`VNOP_IOCTL(rootvnode, FSIOC_KERNEL_ROOTAUTH)` 对自制 HFSX 镜像必然失败。
树里本来就有 owner-root 通路，但 `XNU_OWNER_ROOT_AUDIT` / `XNU_OWNER_ROOT_TRUST` 两个宏
**全树从未定义**，整段裁定是死代码，`owner_authorized` 恒为 0。三处补齐：

1. `bsd/kern/bsd_init.c` 顶部定义上述两个宏（`NX741J_OWNER_ROOT` 注释）；
2. `package/sweet-ufs/sweet_ufs.c` 实现 `native_verified_block_root_authorized(dev_t)`：
   仅当 `dev == su.bdev && su.ready` 时返回 1（只为自己发布的只读卷背书）；
3. payload 去掉 `ufsrw=1 rootrw=1`，让根卷以**只读**挂载（owner 裁定的前提条件）；
   构建脚本 `_tmp/build-iosroot-ro.sh`。

另加取证设施：`panic()` 在 dump 结束时重复打印消息（`NX741J PANIC ECHO: ...`），
解决了"panic 消息被 stackcrawl 滚出 168 行屏幕、只能靠猜"的问题。

镜像 `664ef0a9...`（内核 `9a4a0bfd...`），QEMU 闸门 PASS，23:31:51 刷入。

### 仓库分叉已关闭（同日）

`board.toml`、`proprietary-files.txt`、`configs/nx741j_defconfig`、`package/sweet-ufs/sweet_ufs.c`
原先"构建读 WSL 副本、编辑在 E 盘仓库"，两边内容不同。本轮以**构建侧**（真正编进内核并验证过的那份）
为权威同步进本仓库，旧文件备份在 `docs/backup-20261207/`：

```
$ python3 scripts/check-device-repo-drift.py --tracked <repo>
no drift in build inputs
```

注意：被丢弃的 tracked 版本里有一次未验证的试验（移除 `SoftwareAES` 组件、去掉 `ShengUfs`/
`VirtioMmioBlock`/`VerifiedRoot`、加 `configs/no-native-aes.config`），它从未进入过任何一次
真机启动，因此不作为构建输入保留；相关知识仍记录在 `docs/HARDWARE-INVENTORY.md`。

---

## 三、data-a-live 可直接复用清单

同 SoC（SM8850）、同 iOS（16.7.16）、同用户态身份（iPhone10,3 / D22AP，1125×2436），因此复用价值极高。

| data-a-live 资产 | 用途 | 门槛 |
|---|---|---|
| `xnu/patches/0114–0122` UFS 全栈（含 0118 HIBERN8 退出、0119 WLUN 0xD0 ACTIVE、0122 extent 16k 二分） | 对照我们的 `sweet_ufs.c` 补齐命令序列 | 直接可读可抄逻辑 |
| `0088` extent 根 + `tools/pinfile` | 与我们 `fuxi-root-extents` 同机制 | 已有同类实现 |
| `0028-sweet-ufs-root-device.patch` | 我们驱动的直接前身（UTRRSR/UTRBA 顺序即出自此处） | 已采用 |
| `0113` Oryon Aff2 SMP、`0320` AMP P-spill | 解决 8 核 SMP 崩溃 | 需重导 ADT 常量 |
| `device/DT_FINDINGS.md` | 真机寄存器实测（TLMM `0x0f100000` vs DT `0x0f000000`、GICD/GICR、DPU 13.0、SPMI v8） | **必须按本机 dtb 复核** |
| `0072–0081`、`0248–0253` USB 串口日志 | 取代拍照 | 需确认 ABL 交出 USB 时状态 |
| `tools/mkprelink.py` 的 personality 裁剪策略 | 收窄 roots 的判据 | 可直接照做 |
| `shim/loader/loader.c` | iBoot 替代实现，含 boot_args 布局 | 我们已有 proven-loader |

**必须重做**：product 断言/宏、ADT 物理常量（RAM 基址、splash、UFS、DSP SHM）、屏幕/触摸/面板参数、
extents/slot/RTC 偏移、本机固件包；他们的 `/data` 加密映射前提在我们机器上要按 ZTE 的分区表复核。

---

## 四、修正后的批次计划

1. **P0 统一设备仓库**（D1），否则所有改动都可能打在空气上。
2. **P0 判定门铃卡点**（D6）：读本轮真机照片，区分"写门铃卡死"与"完成永不返回"。
3. **P1 补日志通道**（D4）：移植 USB 串口（data-a-live 0072–0081/0248–0253），把每轮迭代从"拍照"变成"抓日志"。
   备选（已勘察）：本机 QEMU 10.2.1 带 `-device ufs`（UFSHCI）与 `ufs-lu`，理论上可把 UFS 全路径搬到离线；
   但 `proven-loader/tools/qemu_loader.py` 是 `-kernel` 直接进内核、无固件枚举 PCI，要用它得先在负载里写 PCI BAR，
   属于中等规模的一次性投入，暂列 P2。
4. **P1 根卷对齐官方**（D2）：让 UFS 发布根 IOMedia + `native-ufs-root=1` + `root_match_volume_uuid`，
   移除 `rd=ufsroot0` 与 `IOFindBSDRoot` 钩子；QEMU 侧保留"无 UFS 对照"。
5. **P2 收窄 roots**（D3）：按 data-a-live 判据逐批收，每批过 QEMU + 真机。
6. **P2 SMP**（复用 0113/0320 + `board.toml [kernel.prelink] roots` 扩容）。
7. **P3 显示/输入**：官方顺序是"存储→显示亮度→输入→GPU"；本机 `AppleCLCD` 已 `ok=1` 且
   `SWEET FB: AppleCLCD 1216x2688 stride 4864` 已打印，但面板为 1440×3200，缩放策略待定。
8. **P4 记录**：按 `zh_porting/records` 更新 `porting.toml` 并跑 `porting-record.py check`。

## 2026-12-08 Android 恢复

- 固件包：`E:\Nubia_Flash_Brick\NX741J_HyperOS_12.3\Firmware`（boot.img `3d988255…`、vbmeta.img `7abfe2b1…`）。
- 按 `rawprogram4.xml` 写**双 slot**：boot_a @119078、boot_b @497362、vbmeta_a @143706、vbmeta_b @521990（LUN4），四次 `verify: match`。
- `misc`（LUN0 @8200）读回全零，无需清理；`<power value="reset"/>` 复位后 Android 正常启动。
- **未完成**：LUN0 GPT 仍是我方改过的版本（userdata 914.65 GiB + iosroot 16 GiB）。直接写 LBA 0（`gpt_main0.bin`）会让 devprg 崩回 Sahara；若要恢复原厂 GPT，需在**全新 Sahara 会话**里第一步就写，不要先做其他读写。
- 教训：`tree/scripts/*` 每次构建都会被框架仓库同名文件覆盖，改构建逻辑必须改 `/opt/work/nx741j-build/UniXNU/scripts/build-xnu-4k-baseline.sh`。

## 2026-12-08 按文档与参考记录复核：信任缓存/AMFI 的真实缺口

依据：`_tmp/unixnu-porting-docs/zh_concepts_security.md`（官方移植文档）与 `_tmp/data-a-live`（参考移植，HEAD 7c779bd）。

### 文档要求
- `native-trust-cache-runtime` 在 BCM2837 上初始化运行期 trust cache；**保留原版 AppleImage4 与 AMFI**，由它们执行缓存校验。
- `[kernel.prelink] early_security_init` 必须填写 `identifier=address`，在指定地址运行原版 AMFI 初始化器。

### 参考移植做法（PANDORA）
1. `tools/mkprelink.py` 始终 prelink 原版 AMFI；
2. `tools/native_prelink/emit_prelink.py` 依据模块导出的 `_native_prelink_security_init_version` 标记，产出 `early_security_initializers` 映射与 `_NativePrelinkEarlySecurityInit` 属性；
3. `xnu/patches/0151-pandora-original-amfi-early-init.patch` 在 `OSKext::start()` 里于 `mac_late` 之前调用该初始化器，使 AMFI 的 MAC 策略与 `amfi` 接口在 `trust_cache_runtime_init()` 之前就存在。

### 本仓库现状（逐条核对）
| 项 | 状态 | 证据 |
|---|---|---|
| 内核侧消费钩子 `_NativePrelinkEarlySecurityInit` | ✅ 已有 | `OSKext.cpp:8322` |
| 框架侧 `emit_prelink.py` 支持 `early_security_init` | ✅ 已有 | `kits/XnuPrelink/emit_prelink.py:225-240` |
| AMFI / AppleImage4 在 prelink roots | ✅ 有 | `board.toml:43` |
| `board.toml` 的 `early_security_init` | ❌ 被置空 | `early_security_init = ""`（注释已过时） |
| 实际 prelink 报告 | ❌ `early_security_initializers = {}` | `kernel.json` |
| `loadSecurityExtensions()` | ❌ 被整段跳过 | `patches/xnu/0003` |
| Image4 加载 | ❌ 被跳过 | `patches/xnu/0011` |
| Image4 需要的 crypto algorithm 2 | ❌ 未提供 | 0003 补丁注释：`failed to get crypto algorithm: 2` |

### 结论
`amfi/img4if == NULL` 不是"本机没有这些组件"，而是**我们主动跳过了安全扩展装载、且没有填写 `early_security_init`**，于是
`trust_cache_runtime_init()` 走 early-return，锁不初始化 → `query_trust_cache()` 崩溃。
后续应改为按文档接线（填 `early_security_init`、补 ABI 标记、提供 Image4 的 crypto provider、回退 0003/0011 的跳过），而不是继续加跳过补丁。

### 执行顺序（下一步）
1. 确认内核导出 `_native_prelink_security_init_version == 1`（缺则按 0151 补）；
2. 取得 AMFI `__TEXT_EXEC` 内的初始化地址，写入 `board.toml` 的 `early_security_init`；
3. 提供 Image4 需要的 crypto algorithm（SoftwareAES / native AES 闭包）；
4. 回退 `0003`/`0011`，让安全扩展按原生流程装载；
5. 移除我们今天为绕过而加的 `trust_cache_runtime_init` 提前返回与 `query_trust_cache` 早退（它们只是让 panic 换位置）。

### 第 1 步结果（2026-12-08，已验证）
- `_native_prelink_security_init_version` 存在于 `__TEXT`：`0xfffffff007026668`，值 **1**；
- `kits/XnuPrelink/native_prelink.exports()` 读 **LC_SYMTAB**（`N_EXT|N_SECT`），实跑命中 1 次 → ABI 校验通过，内核无需改动。

### 第 2 步进展（候选地址尚未定论）
已取得的确定的量（`kernel.json`）：
| 项 | 值 |
|---|---|
| AMFI `kmod_info_va` | `0xfffffff006a11700` |
| AMFI `start_va` | `0xfffffff00470b798` |
| AMFI `stop_va` | `0xfffffff00470b7b4` |
| `slide` | `-16777216` |

两个阻塞点（都不是推测，是实测）：
1. `kernel.json` **不含** `AppleSecurityExtension` 标志（全文无该字符串）；该标志来自 prelink 的 plan（构建期内存对象，未落盘为文件），需从内核镜像内嵌的 `__PRELINK_INFO` XML 里读；
2. `kernelcache.decompressed` 已被 strip（`llvm-nm | grep -i amfi` 命中 0），无法用符号名直接定位 AMFI 的 `__startup_func`；`llvm-objdump --start-address` 只扫 `__TEXT,__text`，而 `0xfffffff00470b798` 位于 prelink 段（`__PLK_TEXT_EXEC`），因此需要按段反汇编。

下一步方法（按文档与参考移植）
1. 解析 `kernel.macho` 的 `__PRELINK_INFO`，确认 AMFI 的 `AppleSecurityExtension == true`；
2. 在 `__PLK_TEXT_EXEC` 内反汇编 `start_va` 附近，找出 patch 0151 要求的**无参初始化器**（参考移植的 `0xfffffff005704320` 即此性质）；
3. 校验 4 字节对齐 + 段属性（`initprot==5`、无写权限）后写入 `board.toml`。

### 第 1 步（安全扩展标志）结果：PASS
`kernel.macho` 的 `__PRELINK_INFO,__info`（1,785,856 B，150 个 kext 条目）中 AMFI 条目：
| 字段 | 值 |
|---|---|
| `AppleSecurityExtension` | `1` ✓（满足 `emit_prelink.py` 的第 1 条校验） |
| `_PrelinkExecutableLoadAddr` | `0xfffffff003e23cc0` |
| `_PrelinkExecutableSize` | `0xa9d9` |
| `_PrelinkKmodInfo` | `0xfffffff006a11700` |

### 第 2 步（候选地址）进展
AMFI 在 prelink 区以**内嵌 Mach-O**（`ftype=11`，`MH_KEXT_BUNDLE`）形式存在，段表实测：
| 段/节 | 地址 | 大小 |
|---|---|---|
| `__TEXT,__cstring` | `0xfffffff003e24368` | 35348 |
| `__TEXT,__const` | `0xfffffff003e2cd80` | 6080 |
| `__TEXT_EXEC,__text` | `0xfffffff0046fb000` | 117892 |
| `__TEXT_EXEC,__stubs` | `0xfffffff004717c84` | 2820 |
| `__DATA,__data` | `0xfffffff006a11700` | 858 |

重要旁证：`module_entrypoints[AMFI].start_va = 0xfffffff00470b798` 与之前 panic 的 `pc = 0xfffffff004709f90` **都落在 AMFI 的 `__TEXT_EXEC,__text` 内**（`0xfffffff0046fb000…0xfffffff004717c84`）。
即：那次 `Kernel data abort` 确实发生在 AMFI 的 prelink 代码里，与"AMFI 未正确初始化"的判断一致。

阻塞点：该内嵌映像 **符号表为空**（`LC_SYMTAB` 全 0），无法按名字取 `__startup_func`。
下一步方法：反汇编 `0xfffffff00470b798`（AMFI `start`）看它调用的无参初始化函数，或在该 117 KB `__text` 内找调用 MAC 策略/接口注册的函数体，再按 patch 0151 的判据（无参、`mac_late` 之前、段可执行）确认唯一候选。

### 第 2 步候选地址（路径 2：按函数体特征扫描）

方法：不依赖符号表（AMFI 内嵌映像的 `LC_SYMTAB` 全 0），在 `__TEXT_EXEC,__text`（`0xfffffff0046fb000`，117,892 B）内扫描 **ADRP+ADD 指向 `__cstring`** 的字符串引用，再按字符串语义筛选，最后回退到函数入口。

候选：**`0xfffffff004717a4c`**

| 判据 | 结果 |
|---|---|
| 位于 AMFI `__TEXT_EXEC,__text` | ✅ `0xfffffff0046fb000…0xfffffff004717c84` |
| 4 字节对齐 | ✅ |
| 函数入口 | ✅ 前 4 条即 `sub sp, sp, #0x210` / `stp x29,x30,[sp,#16]` / `add x29,sp,#0x10` |
| 无参（patch 0151 要求 `void(*)(void)`） | ✅ 首个 `bl`（第 9 条指令）之前未把 x0…x7 存入栈 |
| 语义 | 函数体引用 `"AMFI failed to initialize. This would compromise system security."`，并在 `+0xa0` 处引用 `"%s: mac_policy_register failed: %d"` |

即：该函数注册 MAC 策略并在失败时判定 "AMFI 未能初始化"，正是 patch 0151 需要在 `mac_late` 之前提前运行的目标。

待办（写 `board.toml` 前）：按文档顺序先补齐 Image4 的 crypto provider（`failed to get crypto algorithm: 2`），否则回退 `0003`/`0011` 后 Image4 仍在同一处 panic。
