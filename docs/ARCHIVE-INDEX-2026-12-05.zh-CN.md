# NX741J 文档与脚本归档索引（2026-12-05）

生成时间：`2026-12-05T21:57:17+08:00`

本索引由 `scripts/generate-handoff-index.py` 自动生成。它覆盖仓库 `docs/` 中
除本生成器三个输出文件以外的文档，以及 `scripts/` 中的全部源文件（不含
`__pycache__/` 与 `.pyc` 编译缓存），记录绝对路径、类别、用途摘要、大小和
SHA-256。三个输出文件自身见其路径和 Git 状态。
大型根镜像、IPSW、完整 9008 报告和构建产物不进入 Git，由交接文档按绝对路径
与哈希引用。

- 文档文件：**99**
- 脚本文件：**96**
- 当前任务：**23**

机器可读清单：`docs/ARCHIVE-INVENTORY-2026-12-05.json`。

## 当前任务快照

| ID | Status | Task |
|---|---|---|
| NX-001 | DONE | Restore Android after iOS experiments |
| NX-002 | DONE | Restore stock efisp |
| NX-003 | DONE | Build original-IPSW HFSX root and fixed extents |
| NX-004 | DONE | Integrate proven loader source into this repository |
| NX-005 | DONE | RAM-only `fastboot boot` path |
| NX-006 | DONE | Static boot/root/extent gate |
| NX-007 | DONE with model limit | Loader/XNU QEMU entry gate |
| NX-008 | DONE | First real-device HFSX mount |
| NX-009 | DONE | launchd and core userspace |
| NX-010 | DONE | Restore GPU userspace components |
| NX-011 | DONE | Capture visible post-GPU lock screen |
| NX-012 | BLOCKED (regression; paused by owner) | Independent efisp/Mu route |
| NX-013 | BLOCKED / deferred | Real-ADT QEMU smoke |
| NX-014 | FROZEN | USB/Wi-Fi/audio/baseband/camera/back display |
| NX-015 | FROZEN | Persistent Data and performance |
| NX-016 | OPEN / deferred | Thermal, sustained GPU, camera and battery policy |
| NX-017 | DONE | Remove failed boot, payload, QEMU and flash-work artifacts |
| NX-018 | DONE | Tracked board/config/XNU-series profiles for both routes |
| NX-019 | DONE, DEVICE RUN PENDING | Restore WSL2 and rebuild Route A from the original IPSW |
| NX-020 | DONE | Fix the `vfs_mountroot -> calling setconf` hang |
| NX-021 | DEVICE WRITTEN / FIRST-BOOT VERIFICATION PENDING | Restore all staged built-in apps |
| NX-022 | CODE COMPLETE / REAL-DEVICE BENCHMARK PENDING | Accelerate 9008 and Android ADB root-image transfer |
| NX-023 | DONE | Create a self-contained DeepSeek Harness handoff archive |

## 文档清单

| Path | Category | Purpose / title | Bytes | SHA-256 |
|---|---|---|---:|---|
| [docs/ANALYSIS-EFISP-VENDORBOOT.md](../docs/ANALYSIS-EFISP-VENDORBOOT.md) | top-level | 物证分析：efisp 引导槽、vendor_boot 载体与工具箱免解 BL | 54,164 | `609ca604a56e38e1e6f0da5478550adfb45fdb62a3cd3b4ae82d36772cd10024` |
| [docs/APP-MIGRATION-2026-12-05.md](../docs/APP-MIGRATION-2026-12-05.md) | top-level | NX741J built-in app migration fix (2026-12-05) | 8,302 | `b71cfc2604ce7d2180415067f8f9af13babd0ad471512f63e4456eb261114e54` |
| [docs/APP-MIGRATION-2026-12-05.zh-CN.md](../docs/APP-MIGRATION-2026-12-05.zh-CN.md) | top-level | NX741J 内置应用缺失修复（2026-12-05） | 14,629 | `956c831f07f6fd19069156ee6a26d9bb30b2e93aa2799a04fc0cb9c69f694e17` |
| [docs/ARCHIVE-2026-11-11.md](../docs/ARCHIVE-2026-11-11.md) | top-level | 归档：2026-11-05 → 2026-11-11 轮次与步骤 | 7,273 | `b20cd708d4f5ad530cf5848ac1574e2b7c7646b4d31350a73487930bc4a4c13a` |
| [docs/BOOT-CHAIN-AUDIT.md](../docs/BOOT-CHAIN-AUDIT.md) | top-level | 启动链（concepts/boot-chain）对照分析 | 5,051 | `c8d715b57e34b3e6e3803e7b7f5eec87b93e0e2dcb8934bb992f16cfd0603172` |
| [docs/BOOT-CHAIN.md](../docs/BOOT-CHAIN.md) | top-level | 启动链（本机实现 vs 官方 `concepts/boot-chain`） | 6,584 | `d7cc0a444fa8cb3804db5197402bbaf2d02dbe55d0d90f66f45aacbc515d3e66` |
| [docs/BOOT-CONFIG-AUDIT.md](../docs/BOOT-CONFIG-AUDIT.md) | top-level | 启动配置（reference/boot-configuration）对照分析 | 4,201 | `fe397270a346c92e695d61f0393e2b08cf5d4f341e64859ac76f0f453d4837c5` |
| [docs/BOOT-CONFIGURATION.md](../docs/BOOT-CONFIGURATION.md) | top-level | 启动配置（nx741j） | 5,174 | `fc3ff70949431955662f9197db292fc8c359ecf1b67d44039a6d6f7e5e4f1d2d` |
| [docs/BOOT-FIRST.md](../docs/BOOT-FIRST.md) | top-level | 先让 iOS 起来（最小路径） | 6,415 | `91a05b3f79b77f059c5cdbd8c0dc4e57c047f0f0f851ab13fc96dc6f0e8e41f9` |
| [docs/BOOT-ROUTES.md](../docs/BOOT-ROUTES.md) | top-level | NX741J boot routes | 14,025 | `4133b52bde20c28c3536daf6adf0b8de099d2242d3b19ee7e6a4a8bd29499da7` |
| [docs/BOOT-ROUTES.zh-CN.md](../docs/BOOT-ROUTES.zh-CN.md) | top-level | NX741J 两条启动路线 | 13,267 | `c08b9b8a7125187ecee4f52837d92fb361833c2a92d084357da4e07153d86ae7` |
| [docs/BUILD-KERNEL-WSL.md](../docs/BUILD-KERNEL-WSL.md) | top-level | 本地 WSL 编译 XNU（以实机 DTB 为准） | 3,087 | `299f7582520f35f1cf83e5bf738092baa123ac2058b895e2c366e315640a08dd` |
| [docs/CLEANUP-2026-12-01.md](../docs/CLEANUP-2026-12-01.md) | top-level | Failed artifact cleanup - 2026-12-01 | 4,209 | `10fa603159824ec5a264fbd50fc0c953b4391742ad7943ef202ccb4ba3fce03e` |
| [docs/COMPONENT-SELECTION.md](../docs/COMPONENT-SELECTION.md) | top-level | 组件选择（nx741j / SM8850） | 5,269 | `4f70aeff0b71c1504ae034e111c94329786b54ece7f484fbcd585793d1ee3935` |
| [docs/CONFIG-MAP.md](../docs/CONFIG-MAP.md) | top-level | 配置/实现归属与操作步骤（编辑前先查这里） | 33,051 | `9bef051a39d41520419c08af78cdccab47374a4a9316429cf5aa24691af90c8a` |
| [docs/DEEPSEEK-HARNESS-2026-12-05.index.json](../docs/DEEPSEEK-HARNESS-2026-12-05.index.json) | top-level | DEEPSEEK-HARNESS-2026-12-05.index.json | 14,863 | `28a62bf267f6163d62de399e2ff3a1e6a418c4a47e0678c7f27d656bbf28c90e` |
| [docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md](../docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.md) | top-level | DeepSeek Harness handoff: NX741J (2026-12-05) | 14,740 | `81746cdfab229409d568c9cf7a0cacd77acdf6c61843a0f47e85fb9100a85cfd` |
| [docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md](../docs/DEEPSEEK-HARNESS-HANDOFF-2026-12-05.zh-CN.md) | top-level | DeepSeek Harness 续作交接：NX741J（2026-12-05） | 15,778 | `25dc80df620d8143a989a7f7d9bb6a47894feb1219e1f5ca97653e173460f4f6` |
| [docs/DESIGN-ufs-smmu-iova0.md](../docs/DESIGN-ufs-smmu-iova0.md) | top-level | Design — UFS DMA through apps_smmu (IOVA 0), per this board's ADT | 4,271 | `d52023733d4866959404237753e4045b3b955f1b612cd05b1a0d65d8d818ebbb` |
| [docs/DEVICE-REPOSITORY-AUDIT.md](../docs/DEVICE-REPOSITORY-AUDIT.md) | top-level | 设备仓库完成度审计（官方 device-repository 页） | 3,181 | `6a07cde8c8f99831a995807c2cddb883b3c96b6814bc27cf194fd2740d4c3ba7` |
| [docs/DEVICE-TEST-2026-11-22.md](../docs/DEVICE-TEST-2026-11-22.md) | top-level | 真机测试记录 — 2026-11-22 | 6,003 | `e1a897fa2c14239ed57a04353d7c3de9e0d18f788a4985c1cd1468f97de9bdd2` |
| [docs/DEVICE-TRANSFER-PERFORMANCE.md](../docs/DEVICE-TRANSFER-PERFORMANCE.md) | top-level | Device transfer performance | 4,432 | `1dec188202e6841db1aae97d57df51d61e737f37fac9375585ccfe5a2cfff0b9` |
| [docs/DEVICE-TRANSFER-PERFORMANCE.zh-CN.md](../docs/DEVICE-TRANSFER-PERFORMANCE.zh-CN.md) | top-level | 真机传输性能 | 4,207 | `f2c90c034bd20a8221c25e6bcad63b5bb3f0881bf9ee177d5a9e0279a6515a5b` |
| [docs/DISPLAY-DT.md](../docs/DISPLAY-DT.md) | top-level | 显示设备树：SDE / DSI / 面板（NX741J） | 7,300 | `0c3c7acb95f1b103d2f07542c2e432281bbec9cb678b259cbf5c742b616adb50` |
| [docs/DRIVER-CHECKLIST.md](../docs/DRIVER-CHECKLIST.md) | top-level | NX741J 驱动适配清单（按官方 drivers 页） | 8,489 | `60bc6dd83a797553f588497a103475bfe60fff6e9c12f73f3a56e1a565acf42d` |
| [docs/DTB-PARAMETERS.md](../docs/DTB-PARAMETERS.md) | top-level | 实机 DTB 硬件参数（NX741J / SM8850） | 7,072 | `2f0f285053c0fd74ba06e558471d3311a4bd0092792207377496a4fce87f1fda` |
| [docs/EFISP-ROUTE-ANALYSIS.md](../docs/EFISP-ROUTE-ANALYSIS.md) | top-level | efisp 引导路线分析（本机实例） | 6,966 | `dcaa06d1d02e89555f7fb9aa95a675b71ecd563fc7fbaeb6d45a8a6da96e189b` |
| [docs/FIRMWARE-DRIVERS.md](../docs/FIRMWARE-DRIVERS.md) | top-level | NX741J 驱动记录（所选组件与设备 package） | 4,321 | `c986caf3502dbf4891403d4b7507fb9c3cb795d11c0fcff7e0b7eda009e06056` |
| [docs/GLOSSARY-LOCAL.md](../docs/GLOSSARY-LOCAL.md) | top-level | 本地术语补充表（GLOSSARY-LOCAL） | 3,110 | `a97c2995a9ca54cb240b8e5222982b8aad643c431b22e819ec7bec085aadf04d` |
| [docs/HANDOFF-2026-11-06.md](../docs/HANDOFF-2026-11-06.md) | top-level | NX741J 工作交接记录（2026-11-06 23:55） | 12,667 | `eaf26f616e9a721b9f0890b9f1ba2dea161aa6a726507a8ffe2b547564772ba1` |
| [docs/HANDOFF-2026-11-07.md](../docs/HANDOFF-2026-11-07.md) | top-level | NX741J 工作交接记录（2026-11-07 01:20） | 23,611 | `4eaa19c24ba836e46c61f7603d67eb7df97406f85daa4fd94f77fc4207ddd545` |
| [docs/HANDOFF-2026-11-09.md](../docs/HANDOFF-2026-11-09.md) | top-level | 交接：2026-11-09 工作区状态 | 4,616 | `d2e5b7d5df0a6b9bce20ad80588c57bba5701f99410198d569404817bcce348a` |
| [docs/HANDOFF-2026-11-22.md](../docs/HANDOFF-2026-11-22.md) | top-level | HANDOFF — 2026-11-22 (bilingual) | 5,182 | `824699f3ff9041e2c91fd69d4c67d9ed0768f0002043176b4e104fb51129acdd` |
| [docs/HANDOFF-2026-12-03.md](../docs/HANDOFF-2026-12-03.md) | top-level | NX741J 当前工作交接 — 2026-12-03 | 18,039 | `f8a5cd71886c94143a46bf4345c0f696c8237ae88e1576d5110ef2a6c9781293` |
| [docs/HARDWARE-INVENTORY.md](../docs/HARDWARE-INVENTORY.md) | top-level | 硬件清单与缺失输入（目标设备实测） | 21,273 | `d9801dd139b02b791bb09ebd7cc5259b998297855216d954480dac6aa8a5240d` |
| [docs/INTEGRATION-2026-11-22.md](../docs/INTEGRATION-2026-11-22.md) | top-level | NX741J 整合记录（2026-11-22） | 7,118 | `35ebf97de3991fbe1bf7928968f29b9fc7a14b7bc9dab507a7e0f6d33c42e42a` |
| [docs/KEXTS-AUDIT.md](../docs/KEXTS-AUDIT.md) | top-level | kext 包（drivers/kexts）对照分析 | 3,271 | `d67dabd5cc9dc11f11ce9bf992d3e6a3ffd6e03e7783dd1288b3fe73394de283` |
| [docs/LAYER4-FIXED.md](../docs/LAYER4-FIXED.md) | top-level | 层 4（菜单 → DarwinBoot）修复记录 | 2,467 | `d182bfdf2f7e37dc17a9da54cf2c89ad51f17aedf5a72641886e7aed4061f5b5` |
| [docs/LAYER4-PROBE.md](../docs/LAYER4-PROBE.md) | top-level | 层 4 探针（V67 → V86） | 5,833 | `0ca3f5b76d0abdd224036ed49cac7515a74aa48f4c077d4087c5edd5ca54c115` |
| [docs/LOCAL-DEVELOPMENT.md](../docs/LOCAL-DEVELOPMENT.md) | top-level | 本地开发配置（nx741j） | 5,641 | `5ec23eb116434a111865546eb4eff63c15f9a24a8f13abcb24a381a65f9b8ef6` |
| [docs/logs/2026-11-14-nxlog-4999.txt](../docs/logs/2026-11-14-nxlog-4999.txt) | logs | 2026-11-14-nxlog-4999 | 5,009 | `1805b6f4b4cc1ae10f741cd07ff49984f3f005bd7b39adcae88c2d86058f0022` |
| [docs/logs/2026-12-05-boot-check.json](../docs/logs/2026-12-05-boot-check.json) | logs | 2026-12-05-boot-check.json | 1,294 | `39a60fa885def58d090442a7d8db30faaeec0b3b993ecee6c426d21ac5bf1a90` |
| [docs/logs/2026-12-05-qemu-fb.png](../docs/logs/2026-12-05-qemu-fb.png) | logs | 2026-12-05-qemu-fb.png | 34,467 | `7e4971314a35d5a6485b4ac7b6e906d2fc8baab4e07121636999c2455f57b620` |
| [docs/logs/2026-12-05-qemu-fb.txt](../docs/logs/2026-12-05-qemu-fb.txt) | logs | 2026-12-05-qemu-fb | 903 | `a0725e048431441d38cacb2a66de05ac57a2b44d62237e705f9471d3eacec92c` |
| [docs/logs/2026-12-05-qemu-regs.txt](../docs/logs/2026-12-05-qemu-regs.txt) | logs | 2026-12-05-qemu-regs | 2,012 | `55d77dcfb9ea8fd9ec17b0fc25a218b8d9798d8ca3a2b767594899ee751a4828` |
| [docs/logs/2026-12-05-qemu.log](../docs/logs/2026-12-05-qemu.log) | logs | 2026-12-05-qemu.log | 200 | `d025db64ae3da83c9842cf9cf20ca7fbcfd1e205816d42f7dc19865469a9456c` |
| [docs/logs/2026-12-05-root-delta.json](../docs/logs/2026-12-05-root-delta.json) | logs | 2026-12-05-root-delta.json | 3,365 | `60c5bb41763ed764d6db179d0611258eb90f7d9d52a816b6792e5f6a00aae8bf` |
| [docs/OFFICIAL-ALIGNMENT-2026-11-22.md](../docs/OFFICIAL-ALIGNMENT-2026-11-22.md) | top-level | 官方路线对齐审计 — 2026-11-22 | 5,328 | `7c68ce4b9ac187887d28ab0c9d758902ad226c4d1f427a23d861236f2a79508d` |
| [docs/OPEN-ITEMS.md](../docs/OPEN-ITEMS.md) | top-level | 未完成项（2026-11-22，历史记录） | 6,802 | `37ff9042cf48f442a44325ae43637a484e4868eb27f525a848bf518ff578c9b8` |
| [docs/PANDORA-UFS.md](../docs/PANDORA-UFS.md) | top-level | 参考 data-a-live（pandora，SM8850）的 UFS 驱动分析 | 3,918 | `8941afa5e308a6d73bcea86599c8d80a356d1135897fb429526786b4b221e9a1` |
| [docs/PAYLOAD-AUDIT.md](../docs/PAYLOAD-AUDIT.md) | top-level | 负载（concepts/payload）对照分析 | 4,172 | `832a21f210226e8ee11849343a7d33a7cdf811d20e69ff960688cb6163c94944` |
| [docs/PORTING-GUIDE-AUDIT.md](../docs/PORTING-GUIDE-AUDIT.md) | top-level | 移植章节全量抓取分析（porting/* 及其超链接） | 4,903 | `a7805437b2818b0ff368d8ab5616b8dbd13e8d726b0d63d330cdbd739fc52561` |
| [docs/PORTING-RECORD.md](../docs/PORTING-RECORD.md) | top-level | NX741J 工作区整合与归档（对齐 UniXNU 技术参考） | 57,427 | `4241425a7a41bd4c31ee1ce2b7bbb2bed174c1a7514bdc6b9d635d46f4777fa7` |
| [docs/POSTBOOT-LOG-2026-11-23.md](../docs/POSTBOOT-LOG-2026-11-23.md) | top-level | NX741J first postboot HFSX log — 2026-11-23 | 2,714 | `0398b5664993cc850847d65e14cdc0557e40bf99533e6c703e863a103eaaedd8` |
| [docs/PROVEN-ROUTE-2026-11-23.md](../docs/PROVEN-ROUTE-2026-11-23.md) | top-level | NX741J proven iOS route — 2026-11-23 | 10,091 | `4a11359701d7d368843b44b2a073b61c6f81c223bc59d5b19cce60e9ffb4c54d` |
| [docs/QEMU-MODEL.md](../docs/QEMU-MODEL.md) | top-level | QEMU 设备模型（先在 QEMU 里跑，再上真机） | 6,287 | `b5f0cc1227a35fd034424082c29f015000f9008b09971748e422572376b2df0e` |
| [docs/route-b/board-2026-11-22.toml](../docs/route-b/board-2026-11-22.toml) | route-b | board-2026-11-22.toml | 16,675 | `fc44d672448e1575d17bb89ea3633362e3a4776ac1e096a2cf2921bcde0390e1` |
| [docs/ROUTE-B-CONTINUE-2026-12-04.md](../docs/ROUTE-B-CONTINUE-2026-12-04.md) | top-level | 路线 B 续作（从 2026-11-22 的 published=2 继续） | 5,516 | `6e008c299c558b6cf32731e7e4b710009958b63f62709a60046f127f1b7ba7c7` |
| [docs/ROUTES-CONSOLIDATED-2026-12-04.md](../docs/ROUTES-CONSOLIDATED-2026-12-04.md) | top-level | 两条启动路线整合（2026-12-04） | 6,858 | `0e583d40cddd5bae4444bf920c0ac69b5f9e4a0975f1b82e3dc4e02acd7d0208` |
| [docs/SESSION-LOG.md](../docs/SESSION-LOG.md) | top-level | 会话轮数与步骤归档 | 2,226 | `bccc7db752772f532e0e236e32a7b2c082794f46bee176555838d58b52c08313` |
| [docs/SHARED-SUPPORT-SELECTION.md](../docs/SHARED-SUPPORT-SELECTION.md) | top-level | 共享支持选择与版本固定 | 5,700 | `a1ef3daffff244267abecb394f0bbdf6352734bd248ece0844f9c4a50d4f39d9` |
| [docs/SHARED-SUPPORT.md](../docs/SHARED-SUPPORT.md) | top-level | 步骤 2：共享支持选择记录 | 5,903 | `80a08709c43569dea0f735b9b1b945f8797df95bc0f89e43888e966d67e8adce` |
| [docs/SMMU-BRINGUP.md](../docs/SMMU-BRINGUP.md) | top-level | ArmSmmu4K 接管 UFS stream 0x60：分步做法 | 5,142 | `32b956d4bb430710c765543ac10be5aa22f3a162a4b3a6c5a73f7b4630e5f265` |
| [docs/STAGE2-CONFORMANCE.md](../docs/STAGE2-CONFORMANCE.md) | top-level | 阶段 2 官方条目逐项核对（修正版） | 7,250 | `def3d8dbd10611353c86918edbe75fd6f5d16a6a7a0175626894547290524088` |
| [docs/START-HERE.md](../docs/START-HERE.md) | top-level | NX741J 新工作区起点（2026-11-05 收尾 / 23:00 更新） | 11,520 | `da121f7752809e32a071b8ea4a8bb30fa6f9630bfec7f42a14ae4121bcb012c2` |
| [docs/STATUS-2026-11-10.md](../docs/STATUS-2026-11-10.md) | top-level | 三页对照归档：启动链 / 移植八步 / 六层栈 | 7,053 | `850e52fa7a8799dbd92c8cb9c7faf8f21fc3233966c48b3d71b0beec7c47c052` |
| [docs/STATUS-2026-11-11.md](../docs/STATUS-2026-11-11.md) | top-level | STATUS 2026-11-11 — storage bring-up, SMMU, and the model gate | 5,209 | `d17fab8a65e440ebbed6b7d8e2fdd4ec3e96343b1bee49a1247e0d393eb3a6b6` |
| [docs/STATUS-2026-11-14.md](../docs/STATUS-2026-11-14.md) | top-level | Status — 2026-11-14 (UFS takeover, SMMU geometry, ring probe) | 3,191 | `04e73b5f4da1fbaff8bb4b3f5275b250694446a0c7e4a78500b672108f94da96` |
| [docs/STATUS-2026-11-15.md](../docs/STATUS-2026-11-15.md) | top-level | Status — 2026-11-15 (UFS: pandora driver port, queue ownership, doorbell) | 7,456 | `63ecfda21dc9e688c938cb9dcc57b69470bcb000f8087cb4f754b1682523987d` |
| [docs/STATUS-2026-11-17.md](../docs/STATUS-2026-11-17.md) | top-level | Status — 2026-11-17 (build chain restored; queue ownership proven; fetch still stalls) | 3,575 | `946ce05280a50a7c152a3382b9fb6653ae6406c7e7991cd580d9e9b8de2d1b1c` |
| [docs/STATUS-2026-11-18.md](../docs/STATUS-2026-11-18.md) | top-level | Status — 2026-11-18 (UFS: the stall is gone, the host still will not consume the doorbell) | 14,668 | `ef40873af3a804443b1e9b6a1db4009f18a7d018c0c61d71013f3cac08fee248` |
| [docs/STATUS-2026-11-19.md](../docs/STATUS-2026-11-19.md) | top-level | Status — 2026-11-19 (UFS: commands complete, data phase is the next wall) | 21,292 | `58df7d0655f6ad2569321b2a5b1491838a26eab8c9bb94dc9530b756e519b997` |
| [docs/STATUS-2026-11-22.md](../docs/STATUS-2026-11-22.md) | top-level | STATUS — 2026-11-22（历史记录） | 9,395 | `25c356459220d3a782fad76782fe8abbc7fb26725e3889cde6388842892310bf` |
| [docs/STEP1-HOST.md](../docs/STEP1-HOST.md) | top-level | 步骤 1 · 构建环境核对（nx741j） | 3,573 | `4f23722ac08d9440aa2995a8793ce48c2c78c790135b1f3a4097aa6455d1bad3` |
| [docs/STEP1-REQUIREMENTS.md](../docs/STEP1-REQUIREMENTS.md) | top-level | 步骤 1「准备主机和仓库」对照：官方文档 × pandora × NX741J | 7,043 | `ba29538702b04a413ed77e34d3c4cf6b0d20286e144c4122d8f0c0ae56806efa` |
| [docs/STEP2-SHARED-SUPPORT.md](../docs/STEP2-SHARED-SUPPORT.md) | top-level | 步骤 2 · 选择共享支持（SM8850 / nx741j） | 4,396 | `f03232cbbd6caf53c732efed4c37ec94b92224f81ceee88ce5019e3844e5a061` |
| [docs/STEP4-BUILD-RESOLUTION.md](../docs/STEP4-BUILD-RESOLUTION.md) | top-level | 步骤 4 · 解析并检查构建配置 | 5,238 | `3d83d74c3a5bb022881d56a89e3bffb8c9598554460d49b38bd0486ef5bd03d4` |
| [docs/STEP5-BRINGUP.md](../docs/STEP5-BRINGUP.md) | top-level | 阶段 5：内核入口 → 平台专家 → kext 引导 | 5,271 | `18cc869a9247787099ab16f20ef408b4f3ea8edace273e6643b35ae7c6969302` |
| [docs/STEP5-DEVICE-TREE-FIRMWARE.md](../docs/STEP5-DEVICE-TREE-FIRMWARE.md) | top-level | 步骤 5 · 硬件描述与固件集成 | 3,773 | `5bab37009e45325cab07316fc58b1cf5d57eb68a8bafc4e79591c4416bf8897e` |
| [docs/STEP6-DRIVERS-MATRIX.md](../docs/STEP6-DRIVERS-MATRIX.md) | top-level | 步骤 6 · 驱动适配矩阵（nx741j） | 15,747 | `c4efa3d6caf9d59291b1cc6dfca048305f0e28cc6a2d861f85c238a3ffc53ba7` |
| [docs/STEP6-PLATFORM.md](../docs/STEP6-PLATFORM.md) | top-level | 步骤 6 · 平台与内存（第 1 阶段） | 3,466 | `bd70e3a9001b075a6172bc04c672476a6d186630505786c65bd678d867af0868` |
| [docs/STEP6-UFS.md](../docs/STEP6-UFS.md) | top-level | 步骤 6 · UFS 存储（第 2 阶段） | 10,591 | `b92c9e7ac13c5a8465c0e9cbd9b7c4fe08d42597abd9ccb52725603f1204272b` |
| [docs/STEPS-AUDIT.md](../docs/STEPS-AUDIT.md) | top-level | 八个移植步骤本地核对（nx741j） | 11,869 | `6bb87da415df066cddf81b78011cd8c1533d83a7187511bc098a40b51a08121b` |
| [docs/STORAGE-BRINGUP.md](../docs/STORAGE-BRINGUP.md) | top-level | UFS 存储 bring-up（ShengUfs 已接入构建） | 3,148 | `09eae0828ec970c1eeb4c77a571fbd0a3686eb22167f76e5cec2fb723879da8b` |
| [docs/STORAGE-POLICY.md](../docs/STORAGE-POLICY.md) | top-level | Verified-root 策略包（本地生成 + 主机验证） | 5,775 | `d7cf4e101cd392aabdd519dcac01b0244e02ac3af4d4a9590c66c3edaf415a5d` |
| [docs/SWEET-ROOT-2026-11-22.md](../docs/SWEET-ROOT-2026-11-22.md) | top-level | Data A Live 固定 extent 根卷整合（2026-11-22） | 7,278 | `08003d9432311ac5ad45d14588de09b49a38c5e55416c206202ca41b20c03a44` |
| [docs/T2-VENDOR-MODULE.md](../docs/T2-VENDOR-MODULE.md) | top-level | T2：编译与厂商内核兼容的模块，读运行中的 MCQ/队列地址 | 6,238 | `32aec0bce97d7786f80b282a7f9565d5ee213268d2390bdc172a96de705688b9` |
| [docs/TASKS-AND-ISSUES.md](../docs/TASKS-AND-ISSUES.md) | top-level | NX741J task, issue, and evidence ledger | 17,106 | `de96bf1da510c0ee115b3d812ea28e6bbe3dc9951aee59f6bbe761f962af315a` |
| [docs/TASKS-AND-ISSUES.zh-CN.md](../docs/TASKS-AND-ISSUES.zh-CN.md) | top-level | NX741J 任务、问题与证据总账 | 15,871 | `07577385d03f1e7f657e2a8b6139e1312ec206b622078e527463e13049155345` |
| [docs/TASKS.md](../docs/TASKS.md) | top-level | 任务总表（当前工作区：`E:\default-workspace\z80u-collect`） | 19,359 | `349cb4ab7f857c62f0f140ecc279c91054efdc40c2e4b94679625eec593ca620` |
| [docs/TOOLBOX-ROOT-VS-UNIXNU.md](../docs/TOOLBOX-ROOT-VS-UNIXNU.md) | top-level | 工具箱免解 BL Root 路线 vs UniXNU efisp 路线 | 4,003 | `7bfd369a2c2fdbbc4942181c23af3756f70d0af369de3202fe3c257e64a85145` |
| [docs/TOUCH-TCM-DRAFT.md](../docs/TOUCH-TCM-DRAFT.md) | top-level | Synaptics TCM 触摸驱动接口草案 | 2,587 | `3082fe6efcc32872a7329da8f1b9db36fbc1ec23a7559f96b9704a8e40359e4c` |
| [docs/UFS-MCQ-RECIPE.md](../docs/UFS-MCQ-RECIPE.md) | top-level | UFS MCQ 模式寄存器/内存布局配方（SM8850 / vendor 6.12.38） | 53,095 | `d90fbe843359cc7a7b34c24ebc4bebcc768555bd55f87b39a191b684a9df820d` |
| [docs/UFS-QCOM-PHY-PORT.md](../docs/UFS-QCOM-PHY-PORT.md) | top-level | 选项 A：移植 ufs-qcom 的 PHY/时钟初始化 | 5,821 | `5883917ebddece67f54298f5ffe9a91751eb8d763c02eb947b874606d907984e` |
| [docs/UFS-VENDOR-DIFF.md](../docs/UFS-VENDOR-DIFF.md) | top-level | 厂商 UFS 驱动反汇编对照（boot_a 提取的 vmlinux） | 6,961 | `b357fcf99145fbf1b35b339365be4567d1f41953814840804afc96bc0034bd24` |
| [docs/WCN7880-ADAPTATION.md](../docs/WCN7880-ADAPTATION.md) | top-level | WCN7880 适配差异清单 | 3,333 | `3229e91d773d41a128193ba10d9cd4bfd8b7b4d395c4375b6e34e6318c545cd3` |
| [docs/WSL-ALIGNMENT-2026-11-22.md](../docs/WSL-ALIGNMENT-2026-11-22.md) | top-level | WSL alignment — 2026-11-22 | 5,067 | `acc32b348cffe0547d55eba70b92f25847f2bd98af3fe107b39fd1ccc5d638a2` |
| [docs/WSL2-REBUILD-QEMU-2026-12-05.md](../docs/WSL2-REBUILD-QEMU-2026-12-05.md) | top-level | 2026-12-05 WSL2 恢复、原始 IPSW 重建与 QEMU 闸门 | 6,656 | `c850371bad3778852389846e3d3670a811fb2499f3233ac4473d9ae193cb3916` |
| [docs/XNU-DRIVERS-AUDIT.md](../docs/XNU-DRIVERS-AUDIT.md) | top-level | XNU 驱动（drivers/xnu-drivers）对照分析 | 3,561 | `6aabbce8ba1aedd74bbdff7decdc64f0e9baf457653b12fc118698c5817444b6` |

## 脚本清单

| Script | Category | Purpose | Bytes | SHA-256 |
|---|---|---|---:|---|
| [scripts/adapt-adt-qemu.py](../scripts/adapt-adt-qemu.py) | QEMU | Move an already-postprocessed ADT's DRAM window to QEMU virt. | 1,635 | `8bfb997a774a32148f8fcd7cd32a92563fc509411cf48628d4beb21ec81f7d68` |
| [scripts/apply-firmware-overlay.py](../scripts/apply-firmware-overlay.py) | build / integration | Copy the NX741J board overlay into the UEFI tree before a firmware build. | 911 | `09a24dca66fc1cf68d7380cfc3cdcb45c13c32bddda94ee6838441a5a574ba41` |
| [scripts/apply-framework-patch.sh](../scripts/apply-framework-patch.sh) | build / integration | Apply the repository's complete UniXNU port patch to a clean pinned checkout. | 994 | `23cf66178ae45a0a377423e164d86c457fa5b8eb8647a22b25952c6f829b0a90` |
| [scripts/apply-hfs-meta-snapshot.py](../scripts/apply-hfs-meta-snapshot.py) | root / HFS / storage | Build a sparse HFSX image containing the live metadata forks only.""" | 1,236 | `798cc910ff319618d549964ea4d3a902e5c9c9bbfe29438cab8d384cec28cf56` |
| [scripts/apply-nx741j-root-bringup.py](../scripts/apply-nx741j-root-bringup.py) | root / HFS / storage | Apply the NX741J iOS 16 bring-up state missing from a plain IPSW root. | 4,129 | `1f5e58a2046d30c9722bdd3f13ead257c18fd754a91b0e887a0c03b78910cdbe` |
| [scripts/apply-wsl-tuning.sh](../scripts/apply-wsl-tuning.sh) | build / integration | Apply build-friendly Linux VM settings inside this WSL distribution. | 431 | `2be361da9dfdbe7916d170b4249761e8e43535397f31943d5fcb0bd56ee483b4` |
| [scripts/assemble-hfs-files.py](../scripts/assemble-hfs-files.py) | root / HFS / storage | Assemble HFS+ file extents read through read-hfs-files-9008.ps1.""" | 1,858 | `8b1f7e403872bfbf21d989e49c7f181976661055b0cb6bc62732adc5976527e9` |
| [scripts/audit-firstboot-migration.sh](../scripts/audit-firstboot-migration.sh) | iOS migration / analysis | 只读审计首启迁移 sentinel、安装容器、lsd 建库与 SpringBoard 状态。 | 4,475 | `22702313f45401ce64db73fa47cadc55e83df1e2c96bfa7526aa67227f7cd73c` |
| [scripts/audit-launchservices-records.py](../scripts/audit-launchservices-records.py) | iOS migration / analysis | 对照 LaunchServices csstore、IconState 和已安装 bundle。 | 2,984 | `38d838124bfe4fff7387dc32ec217e24bff45f57d5ab1eac7094327a9eeaaf55` |
| [scripts/audit-live-dtb.py](../scripts/audit-live-dtb.py) | audit / verification | Compare the nodes this repository claims against the device's live FDT. | 7,066 | `fd0983d4f9e19cf0e1987e5e2d2e57612f32520b333c4bba0ba7a298ede02ee6` |
| [scripts/audit-system-app-trustcache.py](../scripts/audit-system-app-trustcache.py) | iOS migration / analysis | 检查 staged system app 主可执行文件是否命中 payload trust cache。 | 7,758 | `1abbc778759aabcfac9d63e9ff7e00721b673d3bf7d9b845ca8dafcbf64f2add` |
| [scripts/build/fw_2017.sh](../scripts/build/fw_2017.sh) | build / integration | fw 2017 | 366 | `9fbd193a3826d18d6086d60bddffbefbaf892cd24ab1cbcc62d0ad80415e1991` |
| [scripts/build/noaes2_2017.sh](../scripts/build/noaes2_2017.sh) | build / integration | noaes2 2017 | 906 | `4755780c57e5b7839b6213595925d22979d281337815f07fe430231097e32167` |
| [scripts/build/patchbuild.sh](../scripts/build/patchbuild.sh) | build / integration | patchbuild | 482 | `c0fa882abb6ecb2e48064df63afe10f4f3607c66e4f9470fc486e7e41b434238` |
| [scripts/build/pay_step2b_2017.sh](../scripts/build/pay_step2b_2017.sh) | build / integration | pay step2b 2017 | 817 | `be3f08ce70d0b2ea6b320b4e5f2028016470f1a9bcc19f6426427f8d9eef07e0` |
| [scripts/build/qemu_step2_2017.sh](../scripts/build/qemu_step2_2017.sh) | QEMU | qemu step2 2017 | 353 | `93c2af50f667ac8f0735158683180f92e355d0b4ae80d9d7a66d4507a9c8f58f` |
| [scripts/build/README.md](../scripts/build/README.md) | build / integration | Build entry points | 821 | `ccac44d79e0c0fb63d8737c25b5baa463bffbbbbfb2d845b9c01a93c19f0c701` |
| [scripts/build-and-qemu-fast.sh](../scripts/build-and-qemu-fast.sh) | QEMU | Fast iteration chain: kernel -> payload -> firmware -> ONE QEMU boot-chain run. The full gate (scripts/build-and-test.sh) additionally runs the six smoke scenarios and the kext... | 1,990 | `4ad8e8b6a1427558eb345a99eb79db5ac9f1423453940ffac093f47338335a6f` |
| [scripts/build-and-test.sh](../scripts/build-and-test.sh) | build / integration | Route A 的 kernel/payload/firmware 构建与 QEMU 启动门禁。 | 6,238 | `a9ca929550f18cdc2b52c808a76cf4ed7e8cb70c601432d8677a09bbf5a487f1` |
| [scripts/build-fast.sh](../scripts/build-fast.sh) | build / integration | Fast iteration build: kernel -> payload -> firmware, no QEMU smoke. Use scripts/build-and-test.sh for milestones that must pass the gate. | 1,336 | `afb30758bbb7b62cc3cf1f3edd0042c1249c98bc76c8a98b4d0e7cd1883a7b24` |
| [scripts/build-iosroot-nx741j.sh](../scripts/build-iosroot-nx741j.sh) | root / HFS / storage | Build the NX741J iOS 16.7.16 HFS+ root from the original Apple IPSW images. This intentionally has no "golden image" input. The root is assembled from: - the three APFS images e... | 7,246 | `065088e4e688a5b0c0ab06016dd306def259bcd19f4180b7fb0960d03b97838e` |
| [scripts/build-iostorage-family.py](../scripts/build-iostorage-family.py) | root / HFS / storage | Experimental source IOStorageFamily builder retained for ABI investigation. | 7,176 | `e5bf39e6cd2e0993e71b5be3141222f6d1fb8702949f7fe6ab33d9a51e70874c` |
| [scripts/build-payload-modes.sh](../scripts/build-payload-modes.sh) | build / integration | Build the two storage payload modes as separate artifacts. normal-root: official iBoot/UniXNU root path probe12: read-only adopt-queue diagnostic that intentionally reports publ... | 1,821 | `95c2324b3bfcade17485667531388c402bbc4a48d2483771e0f16b2b21257e5b` |
| [scripts/build-proven-route.sh](../scripts/build-proven-route.sh) | build / integration | 从固定输入构建已验证 Route A 根卷、payload 和启动镜像。 | 6,637 | `3f60396d331e10b430447615ec87d74b934c6b5c0f40ea32a079cb7999e2247d` |
| [scripts/build-storage-bringup.py](../scripts/build-storage-bringup.py) | root / HFS / storage | Build and fold the storage ABI support into build/sheng-ufs/libShengUfs.a. | 10,715 | `0706f0840ba1fd413f523b60970f91263beab39ef75f8344a543391c154b066a` |
| [scripts/check-bringup.py](../scripts/check-bringup.py) | audit / verification | Check the level 1-3 bring-up invariants against the built artifacts. | 12,164 | `926527239f46973f5d64711a338b7e586551052803b0a8af6ef44e7c42ad3877` |
| [scripts/check-proven-route.py](../scripts/check-proven-route.py) | audit / verification | Static gate for the NX741J shim-loader -> SWEETXNU -> XNU route.""" | 9,474 | `60acb07a8ba1975ce2d879bc4ad6095f91c4aa4236019cec6ffa8d8fb29cad9c` |
| [scripts/check-sweet-root.py](../scripts/check-sweet-root.py) | audit / verification | Gate the data-a-live extent-root path end to end on the host. | 7,086 | `80f488d23e393c121ff5231008f7b6c0527989f29f305f1bd0ed02ba356972cb` |
| [scripts/check-wsl-env.sh](../scripts/check-wsl-env.sh) | audit / verification | 检查 WSL CPU、内存、工具链、固件树、内核树和构建输入。 | 2,648 | `1fbe4a620dd9d374e5e40bfc653b7da6afd16a2e672826b17e13e944021c440b` |
| [scripts/ci-local.sh](../scripts/ci-local.sh) | utility / research | Local build pipeline for NX741J (replaces GitHub Actions). Usage: scripts/ci-local.sh [--check] [--skip-firmware] [--skip-package] --check resolve + assemble the tree + porting-... | 1,953 | `225b034d4bf02e653cd650dc543d61261983e7f4d50e8f1464ca0a36eebd3068` |
| [scripts/diff-pinned-root.py](../scripts/diff-pinned-root.py) | audit / verification | Map changed 4 KiB blocks of a pinned root image onto userdata extents. | 6,432 | `f1bf33c8b6c6e23137bf2dea5760776c028b26f11b6fafe3d1fb3c87464dc295` |
| [scripts/export-framework-patch.sh](../scripts/export-framework-patch.sh) | build / integration | Export every tracked and untracked framework change against its pinned base. | 1,392 | `6aa8e26ab4b8e451c443a23ba46d21de90c3751183ef9feb06a9b1f14fb1cd7d` |
| [scripts/extract-root-delta.py](../scripts/extract-root-delta.py) | root / HFS / storage | Extract and hash every changed range named by diff-pinned-root.py.""" | 3,059 | `a1a783933e1d3711fabf37c5b03a9e80091e6cd0180ebd73340dc23cd68357c2` |
| [scripts/gen-0021.py](../scripts/gen-0021.py) | utility / research | Emit 0021: mirror the kernel console into a DRAM buffer for the loader. | 4,617 | `bf67b5f013dff0a4dc6f4db52f0ea79df8c873635599c9317ad33846ac9c4f9c` |
| [scripts/generate-handoff-index.py](../scripts/generate-handoff-index.py) | utility / research | 扫描文档与脚本，生成 DeepSeek Harness 的 JSON/Markdown 归档索引。 | 14,274 | `5a01088322db0ce9085a5daa20858082126bd73de56d3bb164d8ed0d5cf7db3d` |
| [scripts/hfs-file-to-pinfw.py](../scripts/hfs-file-to-pinfw.py) | root / HFS / storage | Convert hfs-inode-ranges.py output to mkadt --fw-extents JSON.""" | 1,196 | `25204a52d2fd329e665d7a0b5eaf2c8d27a2357617368e53183a4f83cfa06856` |
| [scripts/hfs-inode-ranges.py](../scripts/hfs-inode-ranges.py) | root / HFS / storage | Resolve HFS+ catalog inode data extents to userdata LBAs.""" | 3,715 | `d17299b2129909d5dd971e8cd332305c8c3e4c1cb650bca3ad6d9080a3a7e099` |
| [scripts/hfs-pinned-ranges.py](../scripts/hfs-pinned-ranges.py) | root / HFS / storage | Map HFS+ metadata fork extents through a pinfile table to userdata LBAs.""" | 4,380 | `6a57a84eb8869609fa862d6dc1faae76833a94ce61750f10a5a10bbb085f3759` |
| [scripts/host/edl-to-fastboot.ps1](../scripts/host/edl-to-fastboot.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 5,755 | `f6bada411d584c20929c45eb61ca154df47dbf6dc16807067697a83cdfe6169e` |
| [scripts/host/enable-wsl-virtualization.ps1](../scripts/host/enable-wsl-virtualization.ps1) | host / 9008 / fastboot | enable-wsl-virtualization.ps1 - run in an elevated PowerShell (Run as Administrator) Enables the Windows features WSL2 needs and reports the remaining BIOS requirement. | 1,657 | `949e52e47a1f4c5ae6fec7291589b14623083dcfcad8d2c83453ed19d281cf0a` |
| [scripts/host/fastboot-boot-proven.ps1](../scripts/host/fastboot-boot-proven.ps1) | host / 9008 / fastboot | 以 RAM-only `fastboot boot` 运行 Route A，不写 boot 分区。 | 3,343 | `339db60ff1933f23a232986f7b4fa97aabe21951f67ca60404f3080e93c284c1` |
| [scripts/host/flash-boota-9008.ps1](../scripts/host/flash-boota-9008.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 13,417 | `652fa760627099ebb4baa30e540a328430930cce34827ebc9aeec55354960f60` |
| [scripts/host/flash-rawdump-9008.ps1](../scripts/host/flash-rawdump-9008.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 3,397 | `920b00afddca30245376405460fafb0aa820791a4b6927af7681e5cac8563eab` |
| [scripts/host/read-9008.ps1](../scripts/host/read-9008.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 4,727 | `cc9346e537f9736896e6672545f27db8d4f781f4c41af6e204b4baaaab5f17c6` |
| [scripts/host/read-hfs-files-9008.ps1](../scripts/host/read-hfs-files-9008.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 5,104 | `ce68f160b1a10530b02e3d824c5ee34d10c50404336da3a3e465112711983479` |
| [scripts/host/read-hfs-meta-9008.ps1](../scripts/host/read-hfs-meta-9008.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 5,526 | `4afa34282226a9b7a134be98161977a3106da6671e2a8edab779bac8e6d1b814` |
| [scripts/host/read-iosroot-extents-9008.ps1](../scripts/host/read-iosroot-extents-9008.ps1) | host / 9008 / fastboot | 从 9008 只读回读固定 39 个根卷 extent。 | 11,154 | `9032682ccb3f8088c785b63a20d679f33ecccd977c07babc69ad16ef1af4bc8a` |
| [scripts/host/repair-super-progress-sector.ps1](../scripts/host/repair-super-progress-sector.ps1) | host / 9008 / fastboot | requires -Version 5.1 | 3,727 | `f8f9014d28650abdc34c3afa274ff8e2b38180b65e6837ffa8f2c110fdcfbc68` |
| [scripts/host/write-iosroot-extents-9008.ps1](../scripts/host/write-iosroot-extents-9008.ps1) | host / 9008 / fastboot | 向固定 39 个 userdata extent 写根镜像，支持 UsbReadback 与 TargetSha 门禁。 | 22,419 | `7e7d0e5037dca6ce8df2687eff3977c2c1b2cbe4a0e24087ba5b9ad3374ced0f` |
| [scripts/host/write-proven-route-9008.ps1](../scripts/host/write-proven-route-9008.ps1) | host / 9008 / fastboot | 写入历史已验证 Route A payload/boot 相关分区，必须显式指定目标。 | 18,995 | `edd9fbf952baa404d9fba5228b33dc88cfa04d681cda307f2766bede45367c64` |
| [scripts/inspect-apfs-window.sh](../scripts/inspect-apfs-window.sh) | audit / verification | List APFS volumes inside one SHNGROOT userdata window without mounting it. | 791 | `caabaa7cf6b2f37a65d8963daf7721717bfa70fce35f8baca5b8970de20777a7` |
| [scripts/inspect-app-migration.py](../scripts/inspect-app-migration.py) | iOS migration / analysis | 检查 staged app、容器和 MCM 迁移状态。 | 5,841 | `8f76cbee776b12ba0c43287550c1779a0a87b394bc21f4f06c50642f5b15f0cf` |
| [scripts/inspect-display-abi.py](../scripts/inspect-display-abi.py) | audit / verification | Inspect the IOMobileGraphicsFamily candidate without assuming an OS version.""" from __future__ import annotations | 3,565 | `f5de439e4b1b6eabf1e1633d6dfeec0ad9836dfc5d10657beedbc3bc9ee569ea` |
| [scripts/inspect-macho-objc-method.py](../scripts/inspect-macho-objc-method.py) | iOS migration / analysis | Inspect Objective-C method metadata in a thin Mach-O. | 8,004 | `3228319c85a8ed5183e64a3f861b9c95ce4bdf38e923798227869718b5c411e2` |
| [scripts/inspect-postboot-root.sh](../scripts/inspect-postboot-root.sh) | audit / verification | Read-only inventory of the app registration and SpringBoard state in a postboot HFSX snapshot. This script never writes to the image or a device. | 5,272 | `09cbe8e3776a0ee7475f14a8870f85a8ca67c56e611c3524fa36d857890da14c` |
| [scripts/install-sweet-ufs.py](../scripts/install-sweet-ufs.py) | root / HFS / storage | Install the data-a-live UFS-root path into the prepared XNU source tree. | 6,448 | `ebfa93656f17dfbbdb3bffb062252a4235dbf04f5d6b7e6c52cb1ff9ad246609` |
| [scripts/install-userdata-anchor.sh](../scripts/install-userdata-anchor.sh) | root / HFS / storage | Install only the 4 KiB NXROOTP1 locator into the final userdata block. The anchor verifies the existing SHNGROOT image; this script never moves or rewrites the root image. Dry-r... | 3,069 | `591f8495b7978a5e58a7feb452dd5bcb48cf9896fa74af385f4b992508029901` |
| [scripts/iosroot-manifest.py](../scripts/iosroot-manifest.py) | root / HFS / storage | Record the exact inputs and hashes of a freshly built NX741J iOS root.""" import argparse import hashlib import json from pathlib import Path | 2,612 | `87fbd5b473ef136552e049d197879e91a09dd96a6b35fd9787784b758f359c2a` |
| [scripts/lookup-dsc-export.py](../scripts/lookup-dsc-export.py) | iOS migration / analysis | Resolve exported symbols in an image inside an iOS dyld shared cache. | 9,148 | `3c87a2eae7b1e7e2fcc68b6e0b4819541e30607e52210c71b46b5416ed27b1df` |
| [scripts/lookup-dsc-symbol.py](../scripts/lookup-dsc-symbol.py) | iOS migration / analysis | Look up symbols in an iOS dyld shared cache local-symbol table. | 2,831 | `8df822df6e137ee289f8f983bcfbb8ed8731adef357e012539b0261e994ca856` |
| [scripts/macho-to-sweet-payload.py](../scripts/macho-to-sweet-payload.py) | iOS migration / analysis | Convert a UniXNU kernel.macho into the SWEETXNU payload container that data-a-live's shim/loader.c understands. | 5,076 | `29d9f80bccc9a1055c9cb5585772c0dbca291353f28e1b01472b102dc3850a28` |
| [scripts/make-loader-gpt.py](../scripts/make-loader-gpt.py) | platform / route | Create the sparse 4K-GPT rawdump disk used by the P7 loader test.""" | 3,466 | `e5aef3ee127f153b58d8dbab2c7bf20e734232472911761021b2c4ca12553520` |
| [scripts/mk-adt-dts.py](../scripts/mk-adt-dts.py) | platform / route | Derive the ADT source from the device's own device tree. | 2,593 | `618a4dcd88007a4d0aa1d675c1f65713210cb60146afa6863a36d0a13430b76f` |
| [scripts/mk-mdss-dtsi.py](../scripts/mk-mdss-dtsi.py) | platform / route | Generate dts/nx741j-mdss.dtsi from the device's live Android FDT. | 24,294 | `d150f3c94d271ae732b00fb28b3ca1d7f3cec5a2f09b06c2b8bcac878edf5126` |
| [scripts/mk-qemu-adt.py](../scripts/mk-qemu-adt.py) | QEMU | Build the QEMU ADT from the device's own device tree. | 3,595 | `dd6046e09dbbfed88949f221c3fa2bef54231e0eaf2a597c8f33abb0a01e7678` |
| [scripts/mk-trustcache-bundle.py](../scripts/mk-trustcache-bundle.py) | iOS migration / analysis | Convert an IPSW trust-cache IM4P into the flat bundle DarwinBoot validates. | 1,964 | `256f9fd456192b3f5a21da508384a58096b0ff684ea5a9475ce4f0049b6b7ae9` |
| [scripts/mk-verified-root-policy.py](../scripts/mk-verified-root-policy.py) | root / HFS / storage | Generate a verified-root policy envelope for an image. | 5,730 | `64d97cce1ce6f827dddcb20c82cc01e2e2c6a541bf72a6bcd397dcf064aeda12` |
| [scripts/package.sh](../scripts/package.sh) | build / integration | scripts/package.sh - one command from a clean checkout to the boot image and payload. Interface, per https://unixnu.com/zh/porting/packaging: scripts/package.sh [--os 17/27/PROF... | 6,858 | `2f9f313272f05856a79e498b2c7fe3d3860b913eae7a4882d52e5315b92e4a0b` |
| [scripts/patch-native-ufs-adopt-fix.py](../scripts/patch-native-ufs-adopt-fix.py) | root / HFS / storage | Board patches for ShengUfs at the revision the UFS porting guide pins. | 17,767 | `5530cdf0c25fb006c543a208130ed7a3269ff75e1d8b4b1cc57502850e448689` |
| [scripts/patch-native-ufs-cold-init.py](../scripts/patch-native-ufs-cold-init.py) | root / HFS / storage | Applies the device driver patch (adopt-transport root publication). | 24,456 | `7b2fd0cef09d099b52a1f73adcbdb79cb7f854178f313d06241ab7e63faf3b97` |
| [scripts/patch-native-ufs-root-anchor.py](../scripts/patch-native-ufs-root-anchor.py) | root / HFS / storage | Teach ShengUfs to locate a relocated SHNGROOT image without nxroot-lba. | 28,214 | `03f2793e2ce0be7b279deb91221a128e43f46f8b606eeeb0d07ad8fe7f857013` |
| [scripts/postprocess-ios-adt.py](../scripts/postprocess-ios-adt.py) | platform / route | Apply the data-a-live contract to UniXNU's live-FDT-derived ADT. | 12,909 | `d6f94cb38ab13246dcc532814c8ffcacac20e726737da6280360deee2b4e5a59` |
| [scripts/prelink-status.py](../scripts/prelink-status.py) | audit / verification | Report prelink qualification status and the evidence still required.""" import json import sys from pathlib import Path | 1,012 | `cbd83405cb9c07cce57e072999c9a88cd9eb9383c13d1b2761c01cfb008e6fcc` |
| [scripts/prepare-local-inputs.sh](../scripts/prepare-local-inputs.sh) | utility / research | Rebuild deterministic payload inputs from the local IPSW extraction. | 892 | `336325955e7fa693912146069f991d9f848ce40f731e57e144423567ae05d0f0` |
| [scripts/prepare-system-app-migration.py](../scripts/prepare-system-app-migration.py) | iOS migration / analysis | 构造受迁移门控的根卷状态，删除可重建数据库并恢复 build state。 | 12,145 | `29d15c804c9a0857c73de60a3253c2e945a1d844ebc22107f4f6ecceab4b5045` |
| [scripts/prepare-verified-root.py](../scripts/prepare-verified-root.py) | root / HFS / storage | Sign SHNGROOT windows and add header-only VerifiedRoot policies to userdata. | 11,641 | `cc3e88411ad12a42b6ae09818c8a58519a203d53c62c6073401f4503aca04e6e` |
| [scripts/probe-mode.py](../scripts/probe-mode.py) | utility / research | Toggle the kernel bring-up probe in board.toml (on: reset after SYMBOL, off: none). | 1,674 | `2309737eccfbef86b1f91719636cec0165caa4f0b5c11876364dfdfa13ae4774` |
| [scripts/qemu-loader-chain.sh](../scripts/qemu-loader-chain.sh) | QEMU | Boot the P7 loader through AAVMF, make it read a sparse 4K-GPT rawdump, then jump into the same FD used by the phone. Host-only MMIO diagnostics are compiled out; GPT, payload/F... | 3,010 | `0a628ac5a4ec730e6ae8dbba9ab6d78c434a58b26a0c26aa3d110090d8d023c2` |
| [scripts/qemu-nx741j.sh](../scripts/qemu-nx741j.sh) | QEMU | Boot the real payload (kernel + ADT + trust cache) through UniXNU and DarwinBoot inside QEMU, so a change can be tested before it touches the phone. scripts/qemu-nx741j.sh <buil... | 5,847 | `d1a5a1802f3fba4cf9526cee422ffa1e4398f28eda902519383863c4462151ea` |
| [scripts/qemu-screenshot.py](../scripts/qemu-screenshot.py) | QEMU | Take one screenshot from a running QEMU over QMP (no display needed). | 1,155 | `af1065a61c26e2bcd248514ec7cd60e9fd1b7374f150460d5729b735afc69eb7` |
| [scripts/read-device-identity.sh](../scripts/read-device-identity.sh) | utility / research | Print the device identity used by build.unique_chip_id and the payload platform seed. The value comes from the bootloader fuse: ro.boot.unique_chip_id. | 790 | `50c790f40be7a1eab76942b83b9d7700454da0cc8a447b70c96d4f14b3d168a3` |
| [scripts/read-iosroot-device.ps1](../scripts/read-iosroot-device.ps1) | root / HFS / storage | Android ADB 流式或 pull 回读根镜像，并强制整镜像 SHA-256。 | 6,116 | `038c161d097c268fa90d4fc6a52ed76ce738841bf3dd67e18ad9a0822580b232` |
| [scripts/repair-app-icon-state.py](../scripts/repair-app-icon-state.py) | utility / research | Find and optionally repair built-in applications missing from IconState. | 4,323 | `cb1ada68e8ee05670948af432c3131db1447d56eef4760ffcfc8100cff19374d` |
| [scripts/run-local-gate.ps1](../scripts/run-local-gate.ps1) | utility / research | run local gate | 1,036 | `caeae12677ca03b5d6afee9900c2fb6ea8d1ad24634c6f06bd8b4878bb90c41b` |
| [scripts/run-proven-loader-qemu.sh](../scripts/run-proven-loader-qemu.sh) | QEMU | 运行已验证 loader/payload/ADT/XNU 的 QEMU 入口测试。 | 1,183 | `90438d58439ee8f4d3da7e895dd48c16849967c9e63e24a5213f0b59bf47f6d6` |
| [scripts/stage-proven-gpu.py](../scripts/stage-proven-gpu.py) | build / integration | Stage the previously proven NX741J Metal bundle and firmware pack.""" | 3,216 | `cb2144df522a3e62b2b2a8b5c6abc6984acfe514b62cd57ab42f85be0051baaf` |
| [scripts/switch-route.sh](../scripts/switch-route.sh) | platform / route | 整体切换 Route A 或 Route B 的 board、defconfig 与 XNU series。 | 3,234 | `6807c4cec573653073aa6bd3dd9e018d39f5fd74040e257ec3fada80c78a5e5d` |
| [scripts/sync-delta-base-from-audit.py](../scripts/sync-delta-base-from-audit.py) | audit / verification | Apply live audit blocks into a partial base image and refresh delta hashes.""" | 2,111 | `1b61cb54b5d2acbe58f21b0be1f21221e5e962beeb9d965d40d9a00bb00d3f49` |
| [scripts/sync-framework-to-wsl.sh](../scripts/sync-framework-to-wsl.sh) | build / integration | Sync only the framework files changed by this port from the E-drive mirror into the active ext4 build tree. Device scripts and board files stay in the device repository and are... | 1,638 | `1a64d0b483926a6cda96eb34d7ad3294ac8893f36b56de5b09cf3bdec23597b0` |
| [scripts/userdata-anchor.py](../scripts/userdata-anchor.py) | root / HFS / storage | Create or inspect the 4 KiB tail locator for a relocated SHNGROOT image. | 5,361 | `3f1faef289e96710324e7d2fd0257495de5ea3116e9cf0b19a005e668b844992` |
| [scripts/verify-app-installation.py](../scripts/verify-app-installation.py) | audit / verification | 对迁移门控根镜像执行 fail-closed 离线验收。 | 8,757 | `04a8105c93777d72d8b2279649beb98234de666fcff2d55ccfbd960103e034ab` |
| [scripts/verify-proven-root.sh](../scripts/verify-proven-root.sh) | audit / verification | Reject a structurally complete HFSX image whose launchd payload is zero or otherwise not the pinned 20H392 executable. | 1,103 | `03e366b274492b67b2ba6e2b3a1dff7c4cd8d6cede8cdb94df223923251d3af9` |
| [scripts/verify-verified-root.py](../scripts/verify-verified-root.py) | audit / verification | Verify header-only policies against the actual windows in userdata-root.img.""" from __future__ import annotations | 4,433 | `41f29a0bdeebb759d4b3b0b9244cc2578ee401ac14eef6ef67a7933126199ef3` |
| [scripts/with-postboot-root.sh](../scripts/with-postboot-root.sh) | root / HFS / storage | 在 WSL 中安全挂载 HFSX 镜像并执行只读检查。 | 1,612 | `4d3f7d7561a8760ff0575ebf4a8ed79e593f3f50d8c4b9c85f6636ce90c19d6e` |
| [scripts/write-iosroot-device.ps1](../scripts/write-iosroot-device.ps1) | root / HFS / storage | Android ADB 暂存上传并用多线程 pinfile rawimport 写入根卷。 | 6,148 | `600d7f771ebbfbf5b3f04e65b03f67665696a0d073108bbde9d210db6a6ff6a2` |
| [scripts/wsl-env.sh](../scripts/wsl-env.sh) | platform / route | Resolve the local Linux build inputs without baking one user's home directory into every build entry point. Callers may override each value explicitly. | 1,778 | `263414b9485cb9a7a87d4a2b2c0f1a7db1a54248f078dc937448720107f3abb3` |
