# 路线 B 续作（从 2026-11-22 的 published=2 继续）

> 目标：恢复 2026-11-22 的官方 UEFI/APFS 配置，重现 `published=2`，然后继续 APFS 选卷 -> launchd。
> 本文只服务路线 B；不要与路线 A（boot_a/HFSX）混用，也不要写 boot_a。

## 0. 前置条件

1. WSL2 可用（当前阻塞：`HCS_E_HYPERV_NOT_INSTALLED`，BIOS SVM 未开 + Windows 虚拟化组件未启用）。
   恢复后确认 `nproc` 约 16、内存约 20 GB。
2. UniXNU 框架检出在 `/opt/work/nx741j-build/UniXNU`，pin `ba9e14fb46cff0f2d3e8b1a006bd9f849cbd5ce6`。
3. 手机可进 9008（Firehose），且原厂 efisp 备份在手（`4df183594a63af28...`）。

## 1. 恢复路线 B 的板级配置

路线 A/B 的 board、defconfig 与 XNU series 已做成可切换 profile。当前默认是
路线 A；切到路线 B：

```sh
scripts/switch-route.sh status
scripts/switch-route.sh route-b
```

导出的 profile：

```text
configs/routes/route-a/board.toml
configs/routes/route-a/nx741j_defconfig
configs/routes/route-a/xnu-series
configs/routes/route-b/board.toml
configs/routes/route-b/nx741j_defconfig
configs/routes/route-b/xnu-series
```

11-22 的原始 board 快照另存于：

```text
docs/route-b/board-2026-11-22.toml
```

当前 route-B profile 保留的是后来的工作版本，额外包含
`nxroot-lba=246662139` 和 `native-ufs-noverify=1`。两者不能混用。

关键差异（相对路线 A profile）：

| 项 | 路线 B（11-22） | 当前路线 A |
|---|---|---|
| `[components] include` | 含 `ShengUfs`、`VirtioMmioBlock`、`VerifiedRoot`、`ArmSmmu4K` | 已移除，只留基础组件 |
| `[kernel] archives` | `patch-native-ufs-*`、`component:ShengUfs`、`build-storage-bringup.py` | 换成 `install-sweet-ufs.py` |
| `[firmware] patches` | `["patches/0001-locate-handle-buffer-unlock.patch"]` | `["patches/0001-locate-handle-buffer-unlock.patch"]` |
| `kernel_args` | `native-source-storage=1 native-ufs-root=1 sheng-pmgr=2 native-ufs-cold-init=1 native-ufs-keepqueue=2` | `native-ufs-root=0 rd=ufsroot0 ufsroot=userdata ufsrw=1 rootrw=1` |
| `[payload.adt] root_match_volume_uuid` | `DADD93F8-DBBF-4B17-A1DF-0F11E64172F7` | 未填 |
| `[payload.adt] postprocess` | 无 | `postprocess-ios-adt.py` |

> 注意：11-22 文档里"root_match_volume_uuid 未填"与 commit 不符；commit 里填的是 OS 卷 UUID。
> 以 commit `3c4ddf7` 的配置为准。
> 11-22 原始快照的 `[firmware].patches` 仍为 `[]`，但当前 route-B profile
> 明确加入 Mu 句柄锁补丁；这是从当时发布成功条件反推的必要修复。

## 2. 应用框架补丁

```sh
cd /opt/work/nx741j-build/UniXNU
git apply --check /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/patches/framework/UniXNU-ba9e14fb-nx741j.patch
git apply /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/patches/framework/UniXNU-ba9e14fb-nx741j.patch
```

补丁提供：`build-arm-driver.py` 的 `UNIXNU_UFS_SOURCE` 覆盖、`payload.py` 的 `[payload.adt].postprocess`、
prelink 对 `IOStorageFamily` 的 `Apple_APFS` 定点补丁（ADRP/ADD，8 字节 `a7bfff90e7ec1691`）。

## 3. 构建（预期产物与 11-22 一致）

```sh
cd /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j
cd /opt/work/nx741j-build/UniXNU
./unixnu kernel --no-deps -D ../UniXNU-nx741j
./unixnu payload --no-deps -D ../UniXNU-nx741j
./unixnu firmware --no-deps -D ../UniXNU-nx741j
```

参考哈希（2026-11-22，输入完全一致时才会重现）：

| 产物 | SHA-256 |
|---|---|
| kernel.macho | `255cdf323d1d00bc5e077a628d9f6687c6f354de7dc2d9739f2923a70dbd3c9b` |
| payload.img | `8801fbd728c35227c193d2aac8dfcf1302ea02a5b2f47c55b07c19f9ab0de95c` |
| SILICIUM_UEFI.fd | `3ce5c6d2c61891975c52846358bff3f3d9744413d61fd732ea48f7507a49a009` |
| boot.img | `dbb6c35c9e133c35fe3b7c2d52a4b129239db68ca3d3018309acce7aa10e004d` |

构建后检查：

```sh
strings <kernel.macho> | grep -c Apple_APFS        # 应为 1（或按补丁报告）
grep -a Apple_APFS <fd> || true
```

## 4. 写机（9008，路线 B 专用）

写三块并回读：

| 区域 | LUN | LBA | 大小 |
|---|---|---|---|
| payload | 0 | 4743976 | 64 MiB |
| Mu FD | 0 | 4760360 | 4 MiB |
| efisp P7 | 4 | 748894 | 3 MiB |

工具：`scripts/host/flash-rawdump-9008.ps1`、`scripts/host/flash-boota-9008.ps1`。

## 5. 启动与验收

1. 启动并等待内核日志写入 NXLOG（rawdump LBA 4764464 起）。
2. 进入 9008 读回 NXLOG。
3. 期望：

```
NATIVE_UFS start provider=nubia,nx741j
NATIVE_UFS bringup: enter
NativeUfs: published SystemOS
NativeUfs: published OS
NATIVE_UFS: publication done=1 published=2
```

4. 若出现 APFS 卷选择/根匹配/launchd 日志，记录并归档；若没有，下一步查：
   - `Apple_APFS` 补丁是否真的进了 prelink 的 `IOStorageFamily`；
   - `root_match_volume_uuid` 与镜像中 OS 卷 UUID 是否一致（`DADD93F8-...`）；
   - `IOMedia` 的 `Content/Content Hint` 是否为 `Apple_APFS`。

## 6. 回滚

- 恢复路线 A 配置：`scripts/switch-route.sh route-a`，重建；
- 恢复 Android：9008 写回原厂 efisp（`4df18359...`），并按需恢复 stock boot；
- 不要在同一轮同时改 `boot_a` 与 efisp。

## 7. 历史证据索引

- `docs/STATUS-2026-11-22.md`：published=2、QEMU 门禁、产物哈希
- `docs/INTEGRATION-2026-11-22.md`：IOStorageFamily 补丁、NXROOTP1、VerifiedRoot
- `docs/route-b/board-2026-11-22.toml`：可直接恢复的板级配置
- `patches/framework/UniXNU-ba9e14fb-nx741j.patch`：框架差异
