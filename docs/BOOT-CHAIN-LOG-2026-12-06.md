# 全链启动日志分析（gated3 首启，2026-12-06）

数据来源：`postboot-gated3-20261206.img`（2026-12-06 01:47 启动、02:23 回读，SHA-256 `dbd51157…1fde184`），
用 `scripts/read-route-log.py --image …` 收集到 `out/proven-route/logs-gated3b/20261206-024448/`。

## 一、链路各段能拿到什么

| 链路段 | 持久化载体 | 本轮是否拿到 |
|---|---|---|
| ABL → efisp/boot_a shim → SWEETXNU payload | 只有屏幕进度行，无持久记录 | ❌（需在 loader 里加写盘） |
| XNU 内核启动 | 内嵌 `NXLOG1` 环（0x20000 B），只在 RAM，panic 前无落盘 | ❌（需实现 `pandora-log-extents` 写入） |
| launchd → 各守护进程 | `/Library/Logs/*.log*` | ✅ 5 个文件 |
| SpringBoard / 应用 | IconState、Data 容器、崩溃报告 | ✅ 见下 |

所以"全链"目前只能覆盖 **内核交棒之后** 的部分；前两段属于已知缺口，不是这次采集漏了。

## 二、时间线（设备时钟从 1970-01-01 00:00 UTC 起算）

| 时刻 | 事件 | 来源 |
|---|---|---|
| 00:00:21 | `logd` 起来，开始 harvest 内核 uuid | logd.0.log |
| 00:00:22 | `lockdownd` 启动（pid 71）、`keybagd` 建新 keybag（seshat 不支持，属正常） | lockdownd.log / keybagd.log.0 |
| 00:00:2x | AKS 给 `/private/var/` 打 allow-list version 4 | AKSSetup.log |
| 00:01:08 | `configd` 通知 USB 已启用 | lockdownd.log |
| 00:16:49 | usermanagerd 开始 persona/会话同步（有 `USESSION_SET_UID … no UserSessionID` 报错） | usermanagerd.log.0 |
| **00:18:12** | `migrator_finished_callback: Data Migration is complete.` + 收到 `com.apple.datamigrator.migrationDidFinish` | lockdownd.log |
| 00:18:16 | accountsd 请求 `com.apple.mobile.tethered_sync:[Notes]` | lockdownd.log |
| 00:28:15 | usermanagerd persona entitlement failure 500 | usermanagerd.log.0 |

## 三、结论

1. **没有内核 panic**：`Panics/` 目录 0 个文件，`panic_count: 0`。
2. **迁移确实跑完**：lockdownd 在 +18 分钟记录 `Data Migration is complete`，与之前 RoleUserMigration 的 `MIHMigrationTime +16 min` 吻合（差 2 分钟是通知链路延迟）。
3. **应用安装独立于迁移**：`/Applications` 175、IconState 3,668 B/50 个标识、Data 容器 156，说明第六版"直接落 bundle"路径工作正常。
4. **AKS / keybag 正常**：allow-list 重写为 v4、keybag 首次创建成功。
5. **两处非致命异常**：
   - `logd` 内部断言失败两次（`assertion failed: 20H392: logd + 90880 … 0x2`），不影响启动；
   - `usermanagerd` 报 `USESSION_SET_UID was set but no UserSessionID` 与 persona entitlement failure，发生在迁移完成前后，属用户会话初始化未闭环，值得后续跟。

## 四、缺口与下一步

1. **让内核日志落盘**：ADT 已经有 `pandora-log-extents` 槽（`mkadt_nx741j.py --log-extents`，`slot.py` 认识该属性），
   只差一个写者。最小实现：在 `sweet_ufs` 上加一个 4 KiB 对齐的启动记录写入，panic 路径把 `NXLOG1` 尾部刷进去。
2. **loader 段也要留痕**：在 SWEETXNU 跳内核前写一条 boot 记录（内核 SHA-256、cmdline、时间戳）到同一区域，
   这样"全链"才有起点。
3. **采集脚本改进（已完成本轮）**：`read-route-log.py` 新增 `Library/Logs/*.log.[0-9]*`、`private/var/logs/*.log`，
   并在 manifest 里输出 `panic_count` / `panics` 列表，之后一眼能看出这次启动有没有 panic。

## 五、可复现命令

```sh
cd repos/UniXNU-nx741j
python3 scripts/read-route-log.py --image out/proven-route/postboot-gated3-20261206.img \
    --out out/proven-route/logs-gated3b
```
