# 真机传输性能

## 范围

本文只涉及已经验证的 NX741J 根镜像传输，不修改 `boot_a`、efisp、GPT、固定
39 个 `userdata` extent 或启动路线。

主机不是瓶颈。`E:` NVMe 顺序读取此前的实测约为 8.5 GiB/s；手机 USB 链路在
同一路径上达到过约 303 MB/s 的 `adb push` 和 256 MB/s 的 9008 extent 写入。

## 9008

Firehose 目标声明 `MaxPayloadSizeToTargetInBytes=1048576`，1 MiB 已经是设备
上限。写完后第二次完整 USB 回读是剩余的主要耗时。

写入脚本现有两种校验模式：

| 模式 | 校验方式 | 用途 |
|---|---|---|
| `UsbReadback` | 经 USB 回读全部 39 个区间并计算哈希 | 安全默认值 |
| `TargetSha` | 发送 32 字节期望摘要，要求目标端执行 `getsha256digest`，再比较返回摘要 | 真机验证后的快速模式 |

`TargetSha` 不只看日志关键字。只有以下条件全部满足才通过：

1. `fh_loader` 退出码为 0；
2. 出现 `verify_programming computed FROM TARGET`；
3. 能解析出目标端 64 位十六进制 SHA-256；
4. 与主机源区间摘要完全一致。

本地 `fh_loader.exe`（`23.06.20.17.11`）支持这些参数。离线模拟已经确认
`--generatesha256file --digestsperfilename=...` 写出的就是原始 32 字节 SHA-256。

```powershell
$repo = 'E:\default-workspace\z80u-collect\repos\UniXNU-nx741j'
$extents = 'E:\default-workspace\z80u-collect\_tmp\nx741j-iosroot-extents-20261122.json'
$image = 'E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img'

powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\host\write-iosroot-extents-9008.ps1" `
  -Image $image -ExtentsJson $extents `
  -ExpectedSha256 'b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61' `
  -VerifyMode TargetSha
```

在真机完整跑完一次 39 个 extent，且报告里 39 个区间都有目标端摘要证据之前，
`UsbReadback` 必须保持为默认值。

## Android ADB 写入

高速路径是：

```text
adb push 16 GiB 到 /data/local/tmp
        -> pinfile rawimport（8 个并行线程）
        -> 强制完整 pinfile rawhash
```

这条路径避开旧的 `adb exec-in | pinfile rawwrite` 管道。同一台手机此前实测
上传约 303 MB/s，八线程 raw import 约 1,440 MB/s；旧管道只有约 55 MB/s。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\write-iosroot-device.ps1" `
  -Image $image -ExtentsJson $extents -Write -ImportThreads 8
```

上传后默认检查设备端文件大小并执行完整 `sha256sum`。`-SkipStageHash` 可以
省掉这次手机侧的 16 GiB 额外读取；导入后的完整 `rawhash` 和 HFSX 签名仍是
强制门禁，因此传输损坏会失败，不会被误认为成功。

先用 8 个导入线程。只有在真机上实测后才有必要比较 4、8、16；不能假定
16 或 64 线程一定能提高 UFS 吞吐。

## Android ADB 读取

默认流式模式是：

```text
adb exec-out pinfile rawread ... > local.part
```

如果已有可信的发布镜像摘要，可以跳过重复的设备端哈希，因为收到的完整文件
仍会和发布 SHA-256 比较：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$repo\scripts\read-iosroot-device.ps1" `
  -OutImage E:\default-workspace\z80u-collect\iosroot-readback.img `
  -ExpectedSha256 'b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61' `
  -SkipDeviceHash
```

`-ReadMode Pull` 会先在 Android 临时存储中生成完整的 rawread 文件，再执行
`adb pull`。它多了一次手机侧传输；只有实测 `exec-out` 低于链路速度大约
一半时才应使用。

## USB 与主机检查

手机此前经 `Port_#0006.Hub_#0002`、父设备
`USB\ROOT_HUB30\5&2c35141&0&0`、AMD `43EE` xHCI 控制器枚举，并在这条路径
达到过 SuperSpeed ADB 速度。优先使用机箱后置直连 USB 口和已知 10 Gb/s 线，
不要经过无源集线器。

传输期间不要在 `E:` 上同时执行大型扫描、哈希、构建或复制。脚本分别报告每个
阶段的速度，以便区分主机存储、ADB 和 Firehose 的性能回退。
