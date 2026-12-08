# 真机 UFS 初始化验证清单（boot_a，9008 刷入）

镜像：`out/proven-route/boota-ufs-steps.img`
- sha256 `de3676645b079aa84f43e85e952cfc7395b196514c2b6c1b0bfd8f781c905218`
- kernel `749f9495b6f5e3c23fe3a0581334488324ffb403d35d9d2129372da4f3c1f0e0`
- 单核 ADT（不带 `--smp`），64 KiB bounce，SMMU 失败不致命

## 刷机步骤

```powershell
# 手机进 9008（音量键 + 插 USB）后：
E:\default-workspace\z80u-collect\wsl\flash-boota-9008.ps1 `
  -Img E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\boota-ufs-steps.img
```

回滚镜像：`out/proven-route/build-tail/loader-boot.img`
（sha `0e89a24786c50af8…`，54,329,344 B，proven Route A）。

## 屏幕上应出现的行（按顺序）

| 行 | 正常含义 | 异常含义 |
|---|---|---|
| `NX741J: boot B4 after kperf_init_early` | kperf 已越过 | 没出现 → kperf/CPU 计数问题 |
| `NX741J: boot C calling bsd_init` | 进入 BSD 初始化 | 没出现 → IOKit 服务阶段卡住 |
| `NX741J: sweet_ufs_rootdev entered (ready 0)` | 根设备钩子生效 | 没出现 → `rd=ufsroot0` 未生效 |
| `SWEET UFS: step 1 node reg 0x1d84000/0x3000` | ADT 节点与寄存器窗口正确 | 打印 `no /sweet-ufs node` → ADT 缺节点 |
| `SWEET UFS: step 2 regs mapped at …` | MMIO 映射成功 | 停在此 → `ml_io_map` 失败 |
| `SWEET UFS: step 2b allocating 81920 bytes` | 连续 DMA 开始分配 | 停在此 → 连续内存不足（真机应充足） |
| `SWEET UFS: step 3 DMA pa 0x…` | 物理地址拿到 | 打印 `no contiguous DMA memory` → 分配失败 |
| `SWEET UFS: step 4 smmu bypass HCS=…` | 读到 UFS 主机控制器状态 | `HCS=ffffffff` → UFS 时钟/电源未开 |
| `SWEET UFS: step 5 smmu bypass -> 0` | SMMU 旁路成功 | `-> 6` + `IDR0=ffffffff` → SMMU 窗口不对 |
| `SWEET UFS: step 6/7 take over host` | 主机接管 | `host not ready (hce/hcs)` → 控制器未就绪 |
| `SWEET UFS: step 8/9 device active` | 链路/设备激活 | 卡在 8 → UIC 命令或链路启动失败 |
| `SWEET UFS: step 10 test unit ready` | SCSI 通道可用 | 卡在 10 → 传输环/中断问题 |
| `SWEET UFS: "userdata" on LUN 0: first block … MiB, read-write` | 分区与 extents 就绪 | `ENXIO` → 分区表/extent 解析失败 |

## 判据

- 只要出现 **step 10 之后**的成功行，就说明 UFS 读写通道打通，可以进入 HFSX 挂载验证；
- 若卡在某一步，记录该行与屏幕最后 5 行，作为下一轮的输入；
- 全程不要动 GPT/super/vbmeta，只写 `boot_a`。
