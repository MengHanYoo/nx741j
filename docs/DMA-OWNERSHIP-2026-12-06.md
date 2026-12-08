# DMA 所有权表（2026-12-06）

官方依据：`/zh/porting/platform` 要求"每个 DMA 设备记录地址位宽、物理→IOVA 映射、SMMU 实例/
stream/context 所有权、缓存策略"，`/zh/porting/ufs` 补充"接管 apps-SMMU 的驱动还要为显示
bank(`dpu-scanout`) 与 WiFi(`wifi=2`+) 建 stage 1 窗口（默认关），音频保持直通"。

当前状态：**没有任何设备启用 SMMU**，全部走 bypass/恒等映射。本表是"描述"层证据，
与 `mkadt_nx741j.py --smmu` 生成的 `/smmu` 节点（`status="disabled"`、
`compatible="qcom,apps-smmu-desc"`，`#iommu-cells=1`，reg `0x15000000/0x100000`）配套。

| 设备 | 驱动/入口 | SMMU 实例 | stream / context | 地址位宽 | 当前映射 | 缓存策略 | 谁配置 |
|---|---|---|---|---|---|---|---|
| UFS | `ShengUfs`（组件） | apps-SMMU `0x15000000` | **未接管**；代码里保留了"从最高 context bank 向下找空闲 bank"的计划与回读校验（`SmmuTakeover.h`），但未启用 | 64-bit（VA64 bypass 校验存在） | bypass / 恒等 | write-back，非共享 | 无（bypass） |
| 显示扫描输出 | `sweet-fbcon` + DPU | apps-SMMU | 未接管（官方要求为 `dpu-scanout` bank 建 stage 1，默认关） | 64-bit | 恒等（framebuffer 物理地址直写） | non-cacheable | 无 |
| GPU | `NativeAdrenoMetal.bundle` + GMU | apps-SMMU | 未接管（官方 `gpu` stream） | 64-bit | 恒等 | write-combined | 无 |
| 触摸 | Synaptics TCM（SPI/QUP4） | apps-SMMU | 未接管 | 32/64 | 恒等 | non-cacheable | 无 |
| 音频 DSP | 无实现 | — | — | — | — | — | — |
| Wi-Fi | 无实现 | — | — | — | — | — | — |
| USB (DWC3) | 无实现 | — | — | — | — | — | — |
| 基带 (IPA/GSI) | 无实现 | — | — | — | — | — | — |

## 启用顺序（官方给的依赖序）

1. **UFS**：先接 apps-SMMU 的最低风险路径——用组件里已有的 `planUfsSmmuBank()` 计划函数，
   选最高空闲 bank、写 `SCTLR=0`（stage 1 关闭）+ `CBAR.TYPE=S1_TRANS_S2_BYPASS`，
   再做 DMA 缓冲的 IOVA 映射；每步保留回读校验（`SMMU bypass disable readback`、
   `SMMU VA64 bypass readback` 已实现）。
2. **显示**：为 `dpu-scanout` 建 stage 1 窗口（默认关），验证扫描输出不被 fault。
3. **WiFi**：`wifi=2+` 时才建窗口。
4. **音频**：保持直通（给转换 context 会复位参考板，官方原文）。

## 与 ADT 的对应

- `--smmu` 现在只写描述节点（不匹配任何驱动，`status=disabled`），默认镜像**不含**该节点，
  保证与已证明可启动的镜像逐字节可比；
- 真正启用时，需要同时给 `/sweet-ufs` 等节点加 `iommus = <&smmu stream>`，并把 `smmu` 节点
  改成 `status="okay"` + 驱动可匹配的 compatible（届时同步更新本表的"当前映射/谁配置"两列）。

## 验收（官方判据映射）

- 表内每个设备都有"实例/stream/context/位宽/缓存/所有者"六项 → ✔（未实现的设备标注 `—`）；
- SMMU 启用后需补：窗口建立日志、fault 计数、关窗口后的回归（显示/WiFi/音频各自）；
- 现阶段可申报的证据等级：`implemented`（描述与计划函数在源码里，未在真机启用）。
