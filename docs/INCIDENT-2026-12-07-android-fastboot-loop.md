# 事故与恢复记录：NX741J 被拉进 fastboot / 无法进入 Android（2026-12-07）

## 症状

- 恢复原厂 `boot_a` 后，Android 能用一段时间，随后**自动重启进入 bootloader**；
- 后来演变成**无限重启到 fastboot**；`fastboot continue` 无效；
- 最终排查过程中设备曾落到 TWRP（recovery 分区）。

## 取证（全部有双向证据）

EDL 读取路径：`scripts/host/read-9008.ps1`；设备内对照：TWRP `adb shell dd`。

| 项 | 读数 | 判读 |
|---|---|---|
| `misc` 第 0 字段 | `bootonce-bootloader`（status=0） | ABL 读到该命令即进 fastboot |
| `current-slot` / `slot-unbootable:a` / `slot-retry-count:a` / `slot-successful:a` | `a` / `no` / `6` / `yes` | **不是** A/B 槽位问题 |
| `vbmeta_a` | `7abfe2b1…`，与 11/09 备份 `f2e9ef88…` 不同 | 与已回写的 `boot_a`（`3d988255…`）**不配套** |
| `boot_a` | `3d988255…` | 与 11/09 设备备份一致，96 MiB = 分区大小，未溢出 |
| `efisp` / `uefi_a` | 与 11/09 备份一致 | 不是这两个分区的改动导致 |
| `userdata` 最后 4 KiB | **`NXROOTP1` 锚点** | 我们的根镜像定位器写在 userdata 末尾 |
| `userdata` 前 1 MiB | **无 F2FS 超级块**（EDL 与设备内 `dd` 双路径一致） | `/data` 文件系统头被覆盖 |
| `metadata` 前 1 MiB | 正常 F2FS | 对照项，只有 userdata 中招 |

## 因果链

更早的 iOS 移植工作把根镜像/锚点写进了 `userdata` → `/data` 超级块被覆盖 →
Android 挂载 /data 失败并崩溃 → ZTE logdump 写 `bootonce-bootloader` 到 `misc` →
下次开机 ABL 直接进 fastboot。`vbmeta_a` 与 `boot_a` 不配套则让 ABL 在个别阶段
直接放弃引导，表现为"无限 fastboot"。

## 处置（实际执行的顺序）

1. 清 `misc` 命令字段（LUN0 LBA 8200，1 扇区），回读校验为全 0；
2. 把 `vbmeta_a` 恢复成与 `boot_a` 配套的 11/09 备份版本（`f2e9ef88…`），回读校验一致；
3. `/data` 无法恢复，用 `make_f2fs` 重建 userdata（952980 MB，format successful）；
4. 用户自行进入 Android，未执行整包刷机。

## 更正：vbmeta 必须与 boot 来自同一个包

事后核对 `NX741J_HyperOS_12.3\Firmware` 里的原厂镜像：

| 文件 | sha256（前 16） | 与设备的关系 |
|---|---|---|
| `boot.img` | `3d988255d51fdaf7` | 就是当时刷入的 `boot_a` |
| `vbmeta.img` | `7abfe2b1bcccd562` | **它的配套 vbmeta**（设备上原本就是这个） |

也就是说 `3d988255 + 7abfe2b1` 本来就是自洽的一对；我把 `vbmeta_a` 换成 11/09 分区备份里的
`f2e9ef88` 反而制造了不配套。当时之所以"换 vbmeta 后不再进 fastboot"，是因为那次写入顺带
把 `misc` 也清了，而不是 vbmeta 帮了忙。

**规则补充**：`boot` 与 `vbmeta` 必须取自同一个固件包；跨包/跨备份混配会直接导致 AVB 失败 →
ABL 进 fastboot。已把这个判断与"自动发现同包镜像对"写进
`scripts/host/restore-android-9008.ps1`（`-DryRun` 可先验证取到的是哪一对）。

## 补充：为什么只重建 userdata 之后仍进 TWRP

`AGENTS.md` 已写明这条硬约束：**全量恢复后 `metadata` 与 `userdata` 必须成对重建**。
本次只重建了 userdata，`metadata` 里仍是旧的 FBE 密钥 → `vold` 挂载 `/data` 失败 →
`reboot: Restarting system with command 'volume-failed'` → ABL 带 `kmparam.mode=recovery`
反复进 recovery（TWRP）。

现场证据吻合：TWRP 里读到的 `/proc/cmdline` 含 **`kmparam.mode=recovery`**。

所以正确的处置顺序应是：

```
make_f2fs -f /dev/block/by-name/metadata
make_f2fs -f /dev/block/by-name/userdata
```

或者按 AGENTS.md 的 fastbootd 版本：`fastboot format:f2fs metadata` + `fastboot format:f2fs userdata`，
然后 `fastboot reboot`。

## 规则（以后必须遵守）

1. **禁止把根镜像/日志/锚点写进 `userdata`**：那是有文件系统的分区。需要大块存放时用
   独立分区或明确保留区，并在写入前打印目标分区名与范围。
2. 任何写入前校验 `镜像长度 ≤ 分区长度`，并把 `分区 / LUN / 起始扇区 / 扇区数` 写进日志。
3. 引导异常先查三件套：`misc` 命令字段、slot 状态、`vbmeta` 与 `boot` 是否配套；
   不要先盲目清 `misc`。
4. 下结论前用两条独立路径互证（EDL 读取 vs 设备内 `dd`），单一路径可能读错偏移。
5. 工具脚本里的 cmdlet 参数名不要用 `$args`/`$im` 之类自动变量（会被覆盖导致脚本静默失效；
   本次 `$args` 冲突就是写入失败的原因之一）。

## 证据文件

- `z80u-collect/_tmp/android-restore/audit/*.bin`（设备分区切片）
- `z80u-collect/_tmp/android-restore/misc.bin`、`misc-after.bin`
- `z80u-collect/_tmp/android-restore/write-slice-9008.ps1`、`audit-9008.ps1`、
  `wait-and-clear-misc.ps1`、`flash-hyperos-9008.ps1`
