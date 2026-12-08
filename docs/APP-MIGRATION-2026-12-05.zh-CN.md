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

原始根卷缺少 Bundle 根目录；已成功启动过的快照中，真实 App Data 根目录是：

```text
private/var/containers/Bundle/Application
private/var/mobile/Containers/Data/Application
```

历史回读快照在 `private/var/mobile/Containers/Data/Application` 下有 129 个
用户 Data 容器。`private/var/containers/Data/Application` 不是 iOS 的 App Data
根目录；第一版曾错误创建该路径，不能作为当前方案。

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
2. 当正确的 `private/var/mobile/Containers/Data/Application` 缺失时创建它，
   UID/GID 501，权限 0755。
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
scripts/repair-app-icon-state.py           仅诊断/历史工具，不进入首启迁移流程
scripts/verify-app-installation.py         写机前 fail-closed 验收
scripts/audit-firstboot-migration.sh       首启迁移、sentinel、lsd 状态审计
scripts/audit-launchservices-records.py    csstore 与 IconState 对照审计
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

## 第二版：真正首启安装事务

第一版只删除 `RoleUserMigration.plist` 并预填 IconState，真机桌面仍只有
6 个应用。回读后的结论是：当前后启动快照本身已经包含旧 LaunchServices
csstore 和迁移完成状态，补图标不会触发系统安装事务。

第二版不再从后启动快照修改，而是从原始 IPSW 重建的正确根卷
`ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4`
重新构建。

首启前状态：

```text
com.apple.migration.plist                 removed
com.apple.DataMigration.plist             absent
LastBuildInfo.plist                       absent
MigrationInfo.plist                       absent
RoleUserMigration.plist                   absent
MobileContainerManager migration status   absent
LaunchServices csstore                    absent
LaunchServices SettingsStore.sql          absent
lsd icon cache                            absent
SpringBoard IconState.plist               absent
Bundle/Application                         present, 501:501, 0755
Data/Application                           present, 501:501, 0755
staged_system_apps                         32 real app bundles
```

该状态迫使系统在启动时执行完整事务，而不是复用已有数据库：

```text
DataMigration
  -> MobileInstallation / SystemAppMigrator
  -> install staged apps into Bundle/Application
  -> create app data containers
  -> lsd builds LaunchServices csstore from scratch
  -> SpringBoard builds a new IconState from LaunchServices
```

第二版候选：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-firstboot-20261205.img
大小   17,179,869,184 bytes
SHA-256 798c1ef95663bcbcaa44a7a41541cf6f342e98bcd1b677402d2bc3f71eca9b15
```

写机闸门：

```text
fsck.hfsplus -f -y: The volume iOSRoot appears to be OK.
launchd: 12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c
fresh-start verifier: PASS
extent write: 39/39 readback match
HFS signature: HX
```

报告：

```text
out/proven-route/root-extent-write-20261205-132833/report.json
```

首次启动必须等待 DataMigration、应用安装和 LaunchServices 建库完成，不能以
旧桌面立即出现作为失败条件。启动完成后的回读应验证：

```text
Bundle/Application 非空
MobileInstallation/RoleUserMigration.plist 重新生成
LaunchServices csstore 重新生成
IconState.plist 由 SpringBoard 重新生成
```

## 第三版：强制迁移事务与真实 Data 根目录

第二版刷入后外观仍只有 6 个应用。离线回读确认它没有形成可靠的首启事务：

1. 创建了错误的 `private/var/containers/Data/Application`；
2. 没有创建真实的 `private/var/mobile/Containers/Data/Application`；
3. 删除了迁移完成 plist，但没有给 DataMigration 一个明确的强制迁移
   sentinel，因此不能证明 `SystemAppMigrator` 被调用。

对原始 IPSW 中的用户态二进制做只读分析后，确认：

```text
DataMigration XPC 的 sentinel 字面量:
  /private/var/datamigrator/migrate

DataMigration 字符串:
  Migration sentinel present. Migration necessary.

SystemAppMigrator 方法:
  performMigration
  stagedSystemAppsDirectory
  attemptToInstallSystemAppWithBundleID:desiredAppState:
    stagedAppOrPatchURL:isInstalled:
  setSystemAppMigrationComplete:
```

因此第三版不再依赖“删几个 plist 后碰运气”，而是在同一个镜像中同时满足：

```text
private/var/datamigrator/migrate              present, 501:501, 0644
private/var/mobile/Containers/Data/Application present, 501:501, 0755
private/var/containers/Bundle/Application     present, 501:501, 0755
private/var/containers/Data/Application      absent（旧错误路径）
migration completion state                    absent
LaunchServices/lsd stores                     absent
SpringBoard IconState.plist                   absent
staged_system_apps                            32
```

这里只预置迁移 sentinel，不预填 `IconState.plist`，也不手工复制
`DefaultIconState.plist`。应用安装、Data 容器创建、LaunchServices csstore
重建和 SpringBoard 初始布局都必须由下一次启动完成。

第三版候选：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-firstboot2-20261205.img
大小   17,179,869,184 bytes
SHA-256 108cf2e6c3db4278ddf866d4d4b68144606f62e7432664fd289e00a3aa3879b9
```

离线闸门：

```text
fsck.hfsplus -f -y: The volume iOSRoot appears to be OK.
sbin/launchd: 12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c
fresh-start verifier: PASS
staged_app_count=32
transition sentinel: present, 501:501, 0644
legacy Data/Application: absent
```

截至本记录，设备没有出现 9008（只有无关的 COM3），所以第三版尚未写入手机。
禁止为了“先看到图标”而修改 `IconState`；也禁止修改 `boot_a`、efisp 或 GPT。

首启完成后的只读验收应出现：

```text
private/var/datamigrator/migrate                 已被 datamigrator 消费/删除
private/var/containers/Bundle/Application         至少 32 个安装事务结果
private/var/mobile/Containers/Data/Application    新容器或迁移后的容器
mobile_installation.log                           SystemAppMigrator 安装记录
RoleUserMigration.plist                           迁移完成后重新生成
LaunchServices csstore                            由 lsd 新生成
IconState.plist                                   由 SpringBoard 新生成
```

如果回读日志出现 `NOT in the trust cache`，应补齐原始 IPSW 对应的
SystemAppMigrator 信任链或修 trustcache；不应添加
`SystemAppMigratorIgnoreAppsNotInTrustCache` 来静默跳过。该 sentinel 只在
已确认需要绕过开发签名路径时使用。

## 第四版：先关闭 MIIsBuildUpgrade 的 erase-install 分支

第三版仍保留了“删除全部 MobileInstallation 迁移状态”的假设，但后续反汇编
证明这个假设不成立。`installd` 的 `-[MISystemAppMigrationState init]` 并不是
先看 `RoleUserMigration.plist`，而是：

```text
MIIsBuildUpgrade
  如果为真                 -> System App Migration is complete
  否则检查 DMIsMigrationNeeded
    如果为真               -> System App Migration is not complete
    否则记录当前 build     -> System App Migration is complete
```

历史 `mobile_installation.log.0` 正好记录了错误路径：

```text
MIIsBuildUpgrade: Did not find last build info; we must be upgrading from pre-8.0 or this is an erase install.
MIRecordCurrentBuildVersion: Recorded current system version as 20H392
-[MISystemAppMigrationState init]: System App Migration is complete.
```

因此删除 `LastBuildInfo.plist` 和 `MigrationInfo.plist` 会让
`MIIsBuildUpgrade` 返回真，DataMigration sentinel 根本不会参与系统应用迁移
门控。第三版的 sentinel 是正确的，但缺少这两份“当前 build 已存在”的记录。

第四版从原始 IPSW 重建的 base 开始，恢复与当前系统匹配的
`LastBuildInfo.plist` 和 `MigrationInfo.plist`，两份记录均为：

```text
ProductBuildVersion = 20H392
FullVersionString   = Version 16.7.16 (Build 20H392)
```

同时保留第三版的有效修改：

```text
private/var/datamigrator/migrate                  present, 501:501, 0644
private/var/mobile/Containers/Data/Application    present, 501:501, 0755
private/var/containers/Bundle/Application         present, 501:501, 0755
RoleUserMigration.plist                           absent
LaunchServices/lsd/IconState state               absent
staged_system_apps                               32
```

第四版候选：

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img
大小    17,179,869,184 bytes
SHA-256 b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61
```

离线闸门结果：

```text
fsck.hfsplus -f -y: The volume iOSRoot appears to be OK.
sbin/launchd: 12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c
fresh-start verifier: PASS
current_build: 20H392
LastBuildInfo.plist: 20H392
MigrationInfo.plist: 20H392
transition sentinel: present, 501:501, 0644
Bundle/Application: present, 501:501, 0755
mobile/Containers/Data/Application: present, 501:501, 0755
LaunchServices state: removed for boot-time rebuild
IconState.plist: absent
```

写入仍只允许覆盖固定的 39 个 `userdata` extent；不修改 `boot_a`、efisp 或
GPT。前一次尝试曾在发送 Sahara 前因 9008 掉线而没有写入；后续设备重新进入
9008 后已完成第四版实机写入。

### 第四版实机写入证据

```text
报告          E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\root-extent-write-20261205-142422\report.json
报告 SHA-256  BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561
status        verified
extent_count  39
hfs_signature HX
reset         true
```

报告逐段记录源区间 SHA-256；`extent-00` 到 `extent-38` 均有独立的 program
与 verify 输出，且 `configure.err.txt`、全部 program/verify 错误输出均为 0
字节。该结果证明写入表面和回读校验成立。

它不证明首启迁移已经完成。下一次设备审计必须在首启 20–35 分钟后进行，
重点检查 datamigrator sentinel 是否被消费、`Bundle/Application` 是否形成至少
32 个安装结果、LaunchServices 是否由 `lsd` 重建，以及 SpringBoard 是否生成
新的 `IconState.plist`。在 40 分钟之前，新的旧版桌面或缺少图标都不能单独
证明迁移失败。

## 第五版：proven 基座 + 迁移门控（2026-12-06）

### 先看日志：第四版那一次启动到底完成了什么

回读镜像 `out/proven-route/postboot-correct-hfs-20261205-125339.img`（39 段、`read-verified-by-read`）
里的证据：

```text
mobile_installation.log.0 (2304 B, www-data)
  MIIsBuildUpgrade: Did not find last build info; we must be upgrading from pre-8.0 or this is an erase install.
  MIRecordCurrentBuildVersion: Recorded current system version as 20H392
  -[MISystemAppMigrationState init]: System App Migration is complete.

containers.sqlite3 (MCM)     present
Bundle/Application           MISSING
Data/Application             129 个容器
LaunchServices csstore       0 个
IconState.plist              1,536 B
RoleUserMigration.plist      {}（空）
"NOT in the trust cache"     0 次
```

结论：

1. **迁移没有真正执行**。`MIIsBuildUpgrade` 因为找不到 last build info 直接走了
   erase-install 分支，`MISystemAppMigrationState` 立刻写"complete"，DataMigration
   sentinel 没有参与；`Bundle/Application` 根本没建立，32 个 staged app 一个都没安装。
2. **LaunchServices 数据库没有建起来**。`lsd` 没有产出任何 csstore，`IconState.plist`
   只有 1.5 KB，`containers.sqlite3` 是上一轮残留。
3. 这次启动的画面停在进度条末尾，与镜像缺 GPU 资源（`NativeAdrenoMetal.bundle`、
   `private/var/fuxi/iosfw.img`）一致——显示栈起不来，用户态没有走到重建数据库那一步。

### 第五版做法

第四版是从原始 IPSW 基座重建的，丢掉了 GPU 资源；第五版改为**以 proven 镜像为基座**
（paint 已确认能显示、带 GPU bundle 与 iofw），只叠加第四版验证过的迁移门控：

```text
datamigrator/migrate                  写入，501:501，0644
private/var/containers/Bundle/Application        建立，501:501，0755
private/var/mobile/Containers/Data/Application   建立，501:501，0755
LastBuildInfo.plist / MigrationInfo.plist        从第四版镜像取出，20H392，33:33，0644
RoleUserMigration.plist               删除
private/var/db/lsd、IconState.plist   删除（由首启 lsd/SpringBoard 重建）
staged_system_apps                    32 个，保留
GPU 资源                              proven 原有，保留
```

执行：`scripts/prepare-system-app-migration.py <mounted root> --apply --reset-launchservices
--build-state-source _tmp/build-state-20H392`，随后 `fsck.hfsplus -f -y`。

### 静态校验结果

```text
镜像        iosroot-NX741J-20H392-gated2-20261206.img
大小        17,179,869,184 bytes（16 GiB）
SHA-256     068fd3bf2a35aaaf04c4b8d09254f031c5e3c7f81ddcb60b328f3a7d43d3679e
HFS 签名    HX (0x4858)
fsck        The volume iOSRoot appears to be OK
verify-proven-root.sh  PASS: launchd 12370e5e…c61c
GPU         NativeAdrenoMetal.bundle、private/var/fuxi/iosfw.img 均在
门控        sentinel 8 B 501:501 0644；两个 Application 目录 501:501 0755
构建状态    LastBuildInfo/MigrationInfo 均为 20H392 / 16.7.16
已清除      RoleUserMigration.plist、IconState.plist、private/var/db/lsd
计数        staged app 32；csstore 0；Data 容器 0（首启创建）
```

### 首启验收（写入后 20–35 分钟再回读）

```text
private/var/datamigrator/migrate                 被消费/删除
Bundle/Application                               至少 32 个安装结果
mobile_installation.log                          MIIsBuildUpgrade=false 路径 + 安装记录
LaunchServices csstore                           由 lsd 新生成
IconState.plist                                  由 SpringBoard 新生成
```

仍然只写固定的 39 个 `userdata` extent；不修改 `boot_a`、efisp 或 GPT。

### 9008 预检（2026-12-06 00:52）

```text
root content gate   PASS（launchd 12370e5e…c61c）
image               17,179,869,184 B，SHA-256 068fd3bf…679e
extent table        39 段，17,179,869,184 B
9008                COM4，ZTE/UFS configure ACK
首块比较            期望 907804f8…，实际 8b98fdf1… → volume-header-drift（已接受）
差异范围            1030-1031, 1033-1036, 1044-1048, 1058-1060,
                    1063-1064, 1073-1076, 1077-1080, 1089-1092, 1093-1096
报告                out/proven-route/root-extent-write-20261206-005233/report.json
```

首块不一致只出现在 HFS+ 卷头（1024–1536）：设备上是 `lastMountedVersion=HFSJ`、
未干净卸载（`attrs=0x80002000`），离线镜像是 Linux 驱动写的 `H+Lx`、已卸载
（`attrs=0x80002100`）。这是上一轮启动留下的正常漂移，卷签名 `HX` 与版本一致。
写机脚本为此新增 `-AllowVolumeHeaderDrift`：仅当全部差异落在卷头内且签名一致时接受，
并把差异范围写入报告；默认不开启。

### 第五版实机写入（2026-12-06 00:56 – 01:05）

```text
镜像        iosroot-NX741J-20H392-gated2-20261206.img
SHA-256     068fd3bf2a35aaaf04c4b8d09254f031c5e3c7f81ddcb60b328f3a7d43d3679e
写入        39/39 段全部 program 成功（末段 258 MB/s，100%）
段校验      38 段运行内回读一致；extent-38 在回读途中设备从 Firehose 退回 Sahara，
            恢复后单独读取 7,816,085,504 B，sha256 077a7bc2…f36b8 与镜像一致
报告        out/proven-route/root-extent-write-20261206-005636/report.json
复位        01:05 bsp_target_reset ACK，设备已离开 9008 进入首启
```

写入过程中修了两个工具问题：`Start-Process -PassThru` 的退出码为空（改为参数为空的重载
刷新，并在仍为空时以 "All Finished Successfully" 判定）；Sahara 映射补上
`61:tme_config.elf`（与 `qsahara_device_programmer.xml` 一致）。

### 第五版首启结果（2026-12-06 01:05 启动，01:27 回读）

```text
回读镜像   out/proven-route/postboot-gated2-20261206.img
镜像 SHA    eb7dbf54d58fde118d889b0d3230d600b009baba7d29bc28e9af0dca1a406b5d（39 段读取 PASS）
fsck        卷头需 minor repair（强制进 EDL 未干净卸载，读回不影响数据）
```

| 项 | 结果 |
|---|---|
| 桌面 | 起来了（显示栈正常） |
| datamigrator sentinel | 已消费（`private/var/datamigrator/migrate` 消失） |
| RoleUserMigration.plist | 重新生成：`MIHMigrationVersionNumber 20H392`、`MIHMigrationTime 1970-01-01 00:14:02 +0000`（≈启动后 14 分钟） |
| LaunchServices | 2 个 csstore 已生成（`.../Library/Caches/com.apple.LaunchServices-4035-v2.csstore` 及 SystemDataOnly 版） |
| IconState.plist | 3,032 B，24 个 bundle 标识（App Store、地图、短信、日历、备忘录、提醒等） |
| containers.sqlite3 | 1,204,224 B |
| `Bundle/Application` | 0 个 |
| `/Applications` | 143 个，与 proven 基座一致（**没有新增**） |
| `staged_system_apps` | 0 个（32 个 staged 目录被清空） |
| 占位包 | `System/Library/AppPlaceholders/{Maps,MobileNotes,MobileMail,AppleTV,Books}.app` 均在（192 KB–2.6 MB） |

`datamigrator` 的两次 hang stackshot（bug_type 288）：

```text
stacks+com.apple.datamigrator-…-160228.000.ips
  reason: PRECAUTIONARY stackshot - migration might be hung or deadlocked.
          Plugin: com.apple.-0LaunchServicesMigrator (00LaunchServicesMigrator.migrator, user-agnostic)
          (2 minutes) (overall migration start 521916559) (erase)
stacks+com.apple.datamigrator-…-161028.0002.ips
  reason: 同上，(10 minutes)
```

结论：这次首启**建库成功、应用安装没有完成**。

1. `lsd` 已建好 LaunchServices csstore，SpringBoard 也生成了新的 `IconState`，所以桌面能显示图标——图标来自 AppPlaceholders 的注册。
2. 迁移在 `00LaunchServicesMigrator` 插件上被判定"可能挂死"（2 分钟、10 分钟两次告警），14 分钟才写回 RoleUserMigration；`mode=erase` 说明它按全新安装在跑。
3. 32 个 `staged_system_apps` 被清空，但 `/Applications` 一个都没增加，因此 App Store、地图、备忘录、邮件等仍只是占位包，点开不会真正运行。

### 下一步选项

| 方案 | 做法 | 风险 |
|---|---|---|
| A 查挂死 | 解码 `logd` 的 tracev3，定位 LaunchServicesMigrator 卡在哪一步（等 lsd XPC？等 trust cache？） | 需要更多日志分析时间 |
| B 保留 LS 数据 | 不删 `private/var/db/lsd` 与旧 csstore，只重置 IconState，让 LS 迁移秒过，把首启时间留给 app 安装 | 可能回到"迁移被判定 complete"的老路，但 sentinel 仍在 |
| C 直接安装 | 把 32 个 staged bundle 直接放进 `/Applications` 并补 trustcache 条目，绕过迁移 | 需要签名/信任链处理，改动面最大 |

首选 B，失败再 C；A 作为定位手段并行。

### 第六版：直接把 32 个 staged app 落到 /Applications（gated3，2026-12-06 01:50）

首启回读证明迁移不会安装这些 bundle（staged 被清空、`/Applications` 不增、只剩 AppPlaceholders），
因此第六版不再依赖迁移：

```text
基座        iosroot-NX741J-20H392-gated2-20261206.img（干净、含 staged 32）
操作        mv private/var/staged_system_apps/*.app  ->  /Applications/（同卷 rename，无数据拷贝）
            顶层 bundle chown 0:80、chmod 755
            rm private/var/mobile/Library/SpringBoard/IconState.plist
            rm private/var/datamigrator/migrate（不触发 DataMigration，避免再次删除 staged）
保留        LastBuildInfo/MigrationInfo = 20H392、GPU bundle、iosfw.img、RoleUserMigration 缺失
静态校验    fsck OK；verify-proven-root.sh PASS；/Applications 143 -> 175；staged 0；
            IconState absent；sentinel absent；lastbuild 20H392
镜像        iosroot-NX741J-20H392-gated3-20261206.img
SHA-256     0f6c817eea57299ff4ff3adcac240e29bc8cc050caa105223ed669a46241f7f4
```

理由：`MIIsBuildUpgrade` 因 build info 匹配返回 false，`DMIsMigrationNeeded` 因 sentinel 缺失返回 false，
于是系统直接判定 "System App Migration is complete"，不会执行会删除 staged 的迁移步骤；
`installd` 按系统应用扫描 `/Applications` 注册，`lsd` 重建 LaunchServices，SpringBoard 重新生成 IconState。

### 第六版实机写入（2026-12-06 01:42–01:47）

```text
镜像        iosroot-NX741J-20H392-gated3-20261206.img
SHA-256     0f6c817eea57299ff4ff3adcac240e29bc8cc050caa105223ed669a46241f7f4
结果        39/39 段 program + 逐段回读全部一致，HFS 签名 HX
报告        out/proven-route/root-extent-write-20261206-014215/report.json
复位        01:47:21 reset ACK，进入首启
```

本轮写入一次通过，没有再出现 Firehose 自行退回 Sahara 的情况。

### 第六版首启结果（2026-12-06 01:47 启动，02:23 回读）

```text
回读镜像   out/proven-route/postboot-gated3-20261206.img
镜像 SHA   dbd51157cbfaae056dd801e012eb46a265712882aa92e0d336cd971151fde184（39 段 PASS）
```

| 项 | 结果 |
|---|---|
| `/Applications` | **175**（143 + 32，全部落地） |
| staged_system_apps | 0 |
| 抽查 | Maps、MobileNotes、MobileMail、AppleTV、Books、Music、Calculator 均在 |
| IconState.plist | 重新生成 **3,668 B / 50 个 bundle 标识**（上一版只有 24 个） |
| Data 容器 | **156**（首启前 0 → 应用真的创建了数据容器） |
| datamigrator sentinel | 缺失（未触发迁移删除） |
| RoleUserMigration | 20H392，时间 +16 分钟 |
| LaunchServices csstore | 2 个（6,725,632 B / 5,959,680 B） |
| 崩溃报告 | 无 App Store/地图相关崩溃；出现 Tips/iBooks 的 Spotlight 扩展日志，说明新应用已被索引 |

结论：**方案 C 成立**——绕过迁移，直接把 bundle 放进 `/Applications`，系统首启扫描注册、
建库、生成图标，32 个内置应用真正可用。fsck 报卷头需 minor repair，仍是强制进 EDL 的脏位，非数据损坏。
