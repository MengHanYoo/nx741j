# iOS 根放到 userdata 尾部（2026-12-06）

目标：**iOS 根不再占用 userdata 头部**，这样写回原厂 `boot_a` 时 Android 的 `/data`
不受影响，能正常启动，不必每次先格式化。

## 一、当前问题

现有 39 段 extent 从 `part_off` 3.5 GB 一直排到 20.3 GB，即 userdata 的**开头 20 GB**：

```text
userdata         LBA 4,875,048..248,838,138（930.6 GiB）
root 39 extents  绝对 LBA 5,743,400 起，约 16.3 GB 区间
```

Android 的 f2fs 超级块、SIT/NAT、checkpoint 都在 userdata 前部，被 iOS 根覆盖后
`/data` 直接无法挂载 → 掉 recovery。这就是"必须成对格式化 metadata/userdata"的根因。

## 二、尾部方案

`scripts/host/plan-iosroot-tail-placement.ps1` 计算尾部位置并生成新的 pinfile JSON：

```powershell
.\scripts\host\plan-iosroot-tail-placement.ps1 `
    -Image E:\...\iosroot-NX741J-20H392-gated3-20261206.img `
    -OutJson E:\...\_tmp\nx741j-iosroot-extents-tail.json
```

实测输出（gated3 镜像，16 GiB）：

```text
image               17,179,869,184 bytes (4,194,304 sectors)
userdata            LBA 4,875,048..248,838,138 (930.6 GiB)
root placement      LBA 242,546,683..246,740,986 (part_off 973,503,016,960)
head left for /data 906.6 GiB
tail margin         8.0 GiB (2,097,152 sectors)
```

即：iOS 根作为**一段连续 extent**放在 userdata 最后 16 GiB 之前，后面再留 8 GiB 余量，
前面 906.6 GiB 全部留给 Android。

## 三、写入流程

1. 生成 JSON（上一节命令，带 `-DryRun` 可先看布局）；
2. 写根（与原来相同，脚本按 extents JSON 计算绝对 LBA）：

   ```powershell
   .\scripts\host\write-iosroot-extents-9008.ps1 -Image <iosroot.img> -ExtentsJson <tail.json> `
       -ExpectedSha256 <sha> -SkipExtentVerify
   ```

   首次写入的尾部区域是空白，`-PreflightOnly` 需要用 `-AllowBlankTarget`
   （目标首扇区全 0x00/0xFF 时接受）；
3. **重建 boot_a**：内核从 ADT 的 root extents 得知根位置，位置变了必须重打 payload：

   ```sh
   ROOT_EXTENTS=<tail.json> KERNEL=<kernel.macho> bash proven-loader/build-payload.sh OUT
   PAYLOAD=OUT/payload.bin bash proven-loader/build-posix.sh OUT
   ```

4. 9008 写 `boot_a`（iOS 用）或写回原厂 `boot_a`（Android 用）——两者可随时切换，
   因为 Android 的数据区没被动过。

## 四、边界与风险

| 风险 | 说明 | 缓解 |
|---|---|---|
| 恢复出厂 / `fastboot format userdata` | 仍然会清掉尾部 | 不要格式化；切换系统只换 `boot_a` |
| Android 数据写满后分配到尾部 | f2fs 认为整块 930 GiB 都归它，剩余空间不足时可能写进尾部 | 保留 8 GiB 尾部余量；关注 Android 剩余空间；硬保证是给 `/data` 做 f2fs 缩容，或改 GPT 切出独立 `iosroot` 分区 |
| 分区表变更 | 切独立分区需要改 GPT | 暂不做，先把尾部方案跑通 |
| 两个系统同时写 | 同一时刻只跑一个（靠 `boot_a` 选择） | 切换前先关机，避免 f2fs 缓存回写给尾部 |

## 五、和现有记录的差异

- **不要**再把 39 段 extent 当成固定布局：尾部方案是"1 段连续 extent"，由 JSON 决定，
  所以 `_tmp/nx741j-iosroot-extents-20261122.json` 只代表旧布局；
- 旧的 pinfile 是 f2fs 实际分配结果（39 段、碎片化），尾部方案是我们主动选的连续区间，
  与文件系统无关，写盘更快（单段、无需逐段查找）；
- 校验方式不变：写后回读 SHA-256，`-SkipExtentVerify` / `-VerifySampleEvery N` 可加速。

## 六、第一次实机测试（2026-12-06 13:01）与踩坑

尾部写入与 ADT 都验证正确：

```text
9008 回读 LBA 242,546,683 起 16 扇区：offset 1024 处签名 HX，61,527/65,536 字节非零
fuxi-root-extents (24 B) = (0, 237,671,635 sectors, 4,194,304 sectors)
                           237,671,635 + 4,875,048 = 242,546,683 ✔
```

但真机 panic。原因**不在布局**，而在重建 payload 时把 cmdline 抄少了：

| payload | cmdline 尾段 |
|---|---|
| 本次（错） | `… ignition_level=1` |
| proven（对） | `… ignition_level=1 wdt_test=no_user_checkin launchd_unsecure_cache=1 wdt=-1 sweetfb_hz=30 sweetfb_fill=1 pandora_scanout=0 pandora_touch_gpio117=0 pandora_gpu=14 pandora_gpu_metal=1 sweetsample=…` |

缺 `pandora_gpu=14` / `pandora_gpu_metal=1` / `pandora_scanout=0` / `sweetfb_*` 后内核在显示初始化阶段就挂，
表现是黑屏 → panic。回滚 `boota-rollback-797e894d.img` 后恢复。

**今后重建 payload 必须整段复用** `scripts/build-proven-route.sh` 的 `EXTRA`（第 38 行），
不要手抄子集。修正后的镜像是 `out/proven-route/build-tail/loader-boot.img`（sha256 `0e89a247…`）。

## 七、实机验证：两系统共存（2026-12-06 14:51–15:04）

修正 cmdline 后按"写根 → 启动 iOS → 写原厂 boot_a → 不格式化启动 Android → 再切回 iOS → 再切 Android"
跑完整循环，全部通过：

| 时刻 | 动作 | 结果 |
|---|---|---|
| 13:59 | 写尾部根（1 段，LBA 242,546,683，4,194,304 扇区，`-SkipExtentVerify`） | 80 s ≈ 205 MiB/s，HFS `HX` |
| 14:10 | 写 iOS 尾部 boot_a（`0e89a247…`，完整 cmdline） | verify match，进度条 → **iOS 桌面** |
| 14:51 | 写原厂 boot_a（`3d988255…`） | verify match |
| 14:53 | `fastboot format:f2fs metadata` + `userdata` | 两条 format successful |
| 15:00 | 写原厂 boot_a 再启动（不格式化） | `boot_completed=1`，`/data` 4.8G |
| 15:01 | 9008 读尾部 16 扇区 | `HX`、61,529/65,536 非零（卷头 2 字节漂移） |
| 15:01 | 写 iOS 尾部 boot_a → 启动 | **iOS 桌面**（Android 格式化后尾部根仍可用） |
| 15:03 | 写回原厂 boot_a → 启动（不格式化） | `boot_completed=1`，`/data` 5.6G（增长而非重建） |

结论：**尾部根与 Android `/data` 可以共存**——切换系统只换 `boot_a`，不再需要格式化。

仍需注意的边界（未变）：

- 恢复出厂 / `fastboot format userdata` 仍会清尾部；
- Android 数据增长到接近 930 GiB 时，f2fs 可能分配到尾部 16 GiB；当前余量 8 GiB，
  长期方案仍是给 `/data` 做 f2fs 缩容或改 GPT 切独立 `iosroot` 分区。
