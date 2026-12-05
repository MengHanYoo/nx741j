# NX741J 内置应用缺失修复（2026-12-05）

## 现象

真机已进入 iOS 16.7.16/20H392，但 Home Screen 只有：

- 相册
- App Store
- 电话
- 短信
- Safari
- 设置

根卷中并未缺少应用文件。

## 只读证据

对当前设备 HFSX 的 39 个固定 extent 做了完整只读回读：

```text
out/proven-route/postboot-correct-hfs-20261205-125339.img
SHA-256 c70b0f22a133d693227313f6fa1405074f9714a4d2674a2ce012226b0d4da8e7
```

检查结果：

| 项目 | 结果 |
|---|---:|
| `/Applications` 应用包 | 142 |
| `private/var/staged_system_apps` | 32 |
| `System/Library/AppPlaceholders` | 32 |
| 用户 Data 容器 | 129 |
| Bundle 容器 | 0 |
| `IconState.plist` 中的初始第三方/内置应用 | 6 |

32 个 staged app 的 bundle ID 都能在 LaunchServices 数据中找到注册项。
但 LaunchServices 登记的是 `/System/Library/AppPlaceholders/...` 占位包，而不是
可执行的 Bundle 容器。

原始根卷和已成功启动过的 `iosroot-GOLDEN.img` 都缺少：

```text
private/var/containers/Bundle/Application
private/var/containers/Data/Application
```

首次启动又存在：

```text
private/var/installd/Library/MobileInstallation/RoleUserMigration.plist
```

因此 installd 记录 `System App Migration is complete`，但没有迁移 32 个 staged
system app。问题不在 GPU、启动器、extent 或应用包内容。

## 修复

工作副本来自当前正确系统的完整回读快照，不使用
`iosroot-GOLDEN.img` 作为构建输入。

修改内容：

1. 创建 `private/var/containers/Bundle/Application`，UID/GID 501，权限 0755。
2. 创建 `private/var/containers/Data/Application`，UID/GID 501，权限 0755。
3. 删除 `RoleUserMigration.plist`，使下一次启动重新评估 staged app。
4. 在 `private/var/mobile/Library/SpringBoard/IconState.plist` 中补齐 32 个
   staged app 和 Camera，共 33 个 bundle ID。

候选根卷：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-apps-20261205.img
大小   17,179,869,184 bytes
SHA-256 5c824af192420c87d1c1c2b88a61c98e18fccd0061a1188c79ec652fd9160cde
```

离线闸门：

```text
fsck.hfsplus -f -y: The volume iOSRoot appears to be OK.
sbin/launchd: 12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c
staged_app_count=32
required_icon_count=33
application directories: UID/GID 501, mode 0755
RoleUserMigration.plist: removed
```

## 实机写入

只写固定 `userdata` 的 39 个 extent，不修改 `boot_a`、efisp、GPT 或 extent
外区域。

```text
报告 out/proven-route/root-extent-write-20261205-131119/report.json
extent 39/39 readback match
HFS signature HX
reset ACK
status verified
```

设备已通过写入工具复位。首启时 installd 应重新建立 staged app 的 Bundle
容器，并保留已经在 LaunchServices 中登记的 bundle ID。

## 验收

实机应出现两组新增 Home Screen 页面。验收顺序：

1. 确认计算器、相机、地图、邮件、备忘录、通讯录等图标出现。
2. 确认打开 App 后进程不立即退出。
3. 若出现图标但启动失败，只读回读新根卷并检查
   `private/var/installd/Library/Logs/MobileInstallation/mobile_installation.log.0`
   与 Bundle 容器数量。

当前不应再改 `boot_a`。问题域已经收敛到 `private/var` 的应用容器和
MobileInstallation 状态。

## 仓库工具

```text
scripts/with-postboot-root.sh              WSL 安全挂载 HFSX 镜像
scripts/inspect-postboot-root.sh           根卷应用与用户态只读盘点
scripts/inspect-app-migration.py           staged app、容器和 MCM 数据库检查
scripts/prepare-system-app-migration.py    创建容器目录并重置迁移标记
scripts/repair-app-icon-state.py           预览或修复 IconState
scripts/verify-app-installation.py         写机前 fail-closed 验收
scripts/host/read-iosroot-extents-9008.ps1 9008 只读回读 39 个 extent
```

Windows PowerShell 不能直接把多行脚本通过管道送入 WSL，否则 CR 会进入路径。
应使用仓库内 LF 脚本，例如：

```powershell
wsl.exe -u root bash /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/with-postboot-root.sh `
  /mnt/e/default-workspace/z80u-collect/iosroot-artifacts/iosroot-NX741J-20H392-apps-20261205.img `
  /usr/bin/python3 `
  /mnt/e/default-workspace/z80u-collect/repos/UniXNU-nx741j/scripts/verify-app-installation.py `
  /opt/work/iosroot-inspect
```
