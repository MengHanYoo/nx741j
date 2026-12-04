# 两条启动路线整合（2026-12-04）

> 本文合并 README、TASKS、BOOT-ROUTES、STATUS-2026-11-22、PROVEN-ROUTE-2026-11-23、HANDOFF-2026-12-03 中分散的路线信息。
> 本文回答走到哪、证据是什么、下一步是什么；BOOT-ROUTES 保留逐条命令与回滚边界。

## 0. 结论

| 路线 | 入口 | 定位 | 当前状态 |
|---|---|---|---|
| A | ABL -> boot_a -> SWEETXNU -> XNU -> HFSX ufsroot0 | 设备已验证主线 | 用户态到 launchd/SpringBoard；只缺可见锁屏（NX-011） |
| B | efisp P7 -> rawdump payload + Mu FD -> BDS -> UniXNUDxe -> DarwinBoot -> XNU | 官方 UEFI 诊断线（**暂停**） | 2026-11-22 曾到 published=2；当前返回到 Mu 句柄枚举 —— 用户要求暂不投入修复 |

两条路线不混用：A 不经过 Mu；B 不写 boot_a。RAM-only 只允许 fastboot boot。

两套 board/config/XNU patch series 已归档为可切换 profile：

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-a
scripts/switch-route.sh route-b
```

仓库默认保持路线 A。切换会修改受 Git 跟踪的三个活动文件，构建完成后应切回
路线 A 再提交无关代码。

> **当前工作范围（用户指示）**：只推进路线 A（NX-011 可见锁屏、WSL 恢复、冻结项解冻前不碰第 7 步）。
> 路线 B 的 Mu 句柄枚举**不作为当前任务**；下文的 B 修复顺序仅作历史记录，等用户明确解冻后再执行。

## 1. 路线 A：ABL -> boot_a（设备主线）

链路：XBL/ABL -> boot_a(Android v4) -> NX741J arm64 loader -> SWEETXNU -> XNU 8796.141.3 -> 固定 39-extent HFSX -> ufsroot0 -> launchd/SpringBoard。

| 项 | 值 |
|---|---|
| boot_a | 54,329,344 B，SHA-256 1417864756da79f212856ef20debe855ced8cca6beec431d243d343f10624398 |
| payload | 54,274,496 B，e701e8a04b2db0786813f5b5daf734b0790dede279e932f5c76baee30542629e |
| loader Image | 54,323,648 B，fa149280590bfefc0e0764bc66f62f2c878a2ad34adc20fb35fe186bb148a17f |
| 根卷 | 39 extents / 4,194,304 blocks / DMA < 36 bit |
| GPU 插件 | 22,438,240 B，04ddea9f0415db9a2fae067521482aa14a938931c1a576cfcb797f7e48a56edf |
| 写机证据 | out/proven-route/device-write-20261123-002700/write-report.json（41 区 / 5,594 块回读一致） |
| 用户态证据 | SpringBoard[26]、backboardd[56]、lsd、com.apple.datamigrator exit(0)；HFSX 文件 184,164 -> 185,376 |

完成度：阶段 1-5 100%；阶段 6 根卷+用户态成立；阶段 8 约 95%。

剩余：NX-011 可见锁屏截图（唯一 OPEN）；第 7 步、持久 Data、性能冻结；Nx741jKeysDxe 在 Mu 下失效，OS 侧 ShengHidInput 是下一步。

边界：日常 scripts/host/fastboot-boot-proven.ps1（只 fastboot boot）；写 boot_a 仅 write-proven-route-9008.ps1，且先审计 live GPT。

## 2. 路线 B：efisp -> Mu（官方 UEFI 诊断线）

链路：ABL -> efisp P7 -> rawdump+0 payload(64 MiB) / rawdump+64 MiB Mu FD(4 MiB) -> FV 拷到 0xFF300000 -> BDS -> UniXNUDxe -> UniXNU.efi -> DarwinBoot -> XNU -> NativeUfs -> 发布 OS/SystemOS。

### B-1：2026-11-22 曾跑到发布

| 项 | 值 / 证据 |
|---|---|
| 内核 | 255cdf323d1d00bc5e077a628d9f6687c6f354de7dc2d9739f2923a70dbd3c9b |
| normal-root payload | 8801fbd728c35227c193d2aac8dfcf1302ea02a5b2f47c55b07c19f9ab0de95c |
| Mu FD | 3ce5c6d2c61891975c52846358bff3f3d9744413d61fd732ea48f7507a49a009 |
| QEMU 门禁 | UNIXNU: BootEntry、MARK #29、EBS ok，panic=0 |
| 真机日志 | published SystemOS -> published OS -> publication done=1 published=2 |
| 未完成 | APFS 选卷、根匹配、launchd；root_match_volume_uuid 未填；复位后 QUSB_BULK |

### B-2：当前构建阻塞在 Mu BDS

日志：SmemStubDxe: no handles to connect；msbootpolicy.efi；Image not found。

### 让 B-1 跑通的三个修复（都在工作区）

1. Mu 句柄锁补丁：package/firmware-overlay/patches/0001-locate-handle-buffer-unlock.patch，由 board.toml [firmware].patches 引用，修正 CoreLocateHandleBuffer 锁顺序。
2. SmemStubDxe 直取 BlockIo：SmemStubDxe.c:288 用 LocateProtocol(gEfiBlockIoProtocolGuid) 代替空句柄库；SsConnectAll 的 0 句柄日志只是提示。
3. UniXNUDxe 直接 StartImage：package/upstream/UniXNUPkg/Driver/UniXNUDxe/UniXNUDxe.c:433，绕开 BDS/MsBootPolicy fallthrough。

### 为什么现在回归

- apply-firmware-overlay.py 只拷贝文件，不自动应用补丁；补丁依赖固件构建流程。
- package/upstream 的 UniXNUDxe 修改只有组装进 UniXNUPkg 才生效。
- 当前 FD 若是旧构建/未打补丁，就会出现 B-2 三条日志。

### 修复顺序（历史记录；当前暂停，不执行）

1. UEFI 树 git apply --check 0001-locate-handle-buffer-unlock.patch；
2. ./unixnu firmware -D ../UniXNU-nx741j 重建 4 MiB FD；
3. strings SILICIUM_UEFI.fd | grep -E UniXNUDxe|msbootpolicy 确认 direct-start 在卷内；
4. 9008 写 payload + FD + efisp P7，回读校验；
5. 启动读 NXLOG：应见 UniXNUDxe: Boot#### registered 后直接进 UniXNU，不再出现 msbootpolicy 错误；
6. 回到 B-1 的 published=2，再谈 APFS 选卷/launchd。

## 3. 同一把尺子的对比

| 维度 | A（boot_a） | B（efisp/Mu） |
|---|---|---|
| 官方架构层数 | 跳过 UEFI/管理器/DarwinBoot（loader 直入） | 走全六层 |
| 设备可用性 | 约 95%（差可见锁屏） | 历史峰值约 50%（published=2）；当前约 30%（Mu BDS） |
| 内核/用户态证据 | HFSX 挂载 + launchd/SpringBoard | 内核到 NativeUfs + published=2；无 APFS 选卷/launchd |
| 主要卡点 | NX-011 可见锁屏 | Mu BDS 句柄（回归）+ APFS 选卷 |
| 冻结项 | 第 7 步、Data、性能 | 同左 |
| 操作风险 | 只 fastboot boot；写 boot_a 需 9008 审计 | 写 efisp/rawdump 需 9008；单槽无 A/B |

## 4. 本次整合发现的文档修正

| 问题 | 处理 |
|---|---|
| README Stage 6 (UFS) 仍写 publishing the windows as IOMedia is next | 已被 2026-11-22 的 published=2 推翻，应标注已发布、APFS 选卷未验证 |
| STATUS-2026-11-22 称 root_match_volume_uuid 已写入 board.toml/ADT | 实际 board.toml 只有 [userdata.verified_root.volume_uuid]，ADT 根匹配未填 |
| README 只写 efisp stops in Mu | 漏掉 2026-11-22 的 published=2 历史，应注明曾到发布、当前回归 |
| HANDOFF-2026-12-03 未提 B-1 | B 的定位应改为官方线，历史到过发布 |

## 5. 证据索引

- docs/BOOT-ROUTES.md、docs/BOOT-ROUTES.zh-CN.md：命令与回滚
- docs/STATUS-2026-11-22.md、docs/INTEGRATION-2026-11-22.md：B-1 的 published=2 与哈希
- docs/PROVEN-ROUTE-2026-11-23.md、docs/POSTBOOT-LOG-2026-11-23.md：A 的根卷、写机、用户态日志
- docs/TASKS-AND-ISSUES.md：NX-001…NX-017
- out/proven-route/：写机报告与后置 HFSX 快照
- package/firmware-overlay/patches/0001-locate-handle-buffer-unlock.patch、SmemStubDxe.c、UniXNUDxe.c：B-2 修复
