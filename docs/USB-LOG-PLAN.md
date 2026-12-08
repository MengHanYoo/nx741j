# USB 日志通道移植计划（P1，替代拍照取证）

## 为什么要做

现在每一轮真机验证都靠人工拍照：控制台只有 168 行回卷缓冲，`NXS 7/8 ↔ 8/8` 重试还会把判定行顶掉，
一轮取证 3–5 分钟且容易漏读。data-a-live 已经用 USB 把内核日志送出来，直接复用它的实现最省事。

## 参考实现有两条路线（`_tmp/data-a-live`）

| 路线 | 补丁 | 体量 | 说明 |
|---|---|---|---|
| 轻量自研 USB 设备栈 | `0072-sweet-usb-probe`、`0073-sweet-usb-device-ep0`、`0074-sweet-usb-vbus-override`、`0075-sweet-usb-ecm`、`0076-sweet-usb-rx-mbuf`、`0077-sweet-usb-live-log`、`0081-sweet-usb-link-state` | 约 40 KB | 只做枚举 + EP0 + ECM + 日志搬运，够用 |
| 完整 USB 串口驱动 | `0248-usb-probe`、`0249-usb-serial`（264 KB）、`0250-usb-map-first`、`0251-usb-map-kernel-map`、`0253-usb-final-drain` | 约 280 KB | 走内核 USB 栈，改动面大、与 4 KiB 页/预链接的交互要重测 |

**选择：先走轻量路线（0072/0073/0074/0077）**，目标是"能读到 `SWEET UFS:` 的判定行"，
不追求网络功能；ECM（0075/0076）留到需要传文件时再说。

## 最小里程碑

1. **M1 枚举**：设备在主机上以自定义 VID/PID 出现（`0072`）→ 验证 DWC3 寄存器基址与 PHY 上电序列；
2. **M2 EP0 控制传输**：能应答 `GET_DESCRIPTOR`（`0073`）；
3. **M3 VBUS 覆盖**：本机是设备模式，需强制 VBUS 有效（`0074`）；
4. **M4 日志搬运**：把 `printf`/`kprintf` 的输出同时送进 EP（`0077`），主机侧用 `pyusb`/`lsusb -v` 读；
5. **M5 落地**：`NXF:`/`SWEET UFS:` 行能在主机终端实时出现，拍照取证退出流程。

## 风险与前置

- 需要先确认本机 USB 控制器实例（DWC3 @ QCOM）与 PHY 的寄存器基址：`docs/HARDWARE-INVENTORY.md` 目前没有，
  要从 stock DT（`/sys/firmware/fdt` 或 `dtbo_a.img` 反编译）补；
- `0075/0076` 用到 mbuf，若内核 `NETWORKING` 裁剪要一并确认；
- 走这条路线会往 `IOUSBHostFamily` 旁边加设备侧代码，必须确保不进入预链接 roots（否则内核体积和启动行数都会变）；
- 每次改动仍要过 QEMU 闸门（USB 部分在 QEMU 里不枚举，但内核不能因此起不来）。

## 下一步顺序

1. 从 `dtbo_a.img` 反编译出 USB 节点，补进 `docs/HARDWARE-INVENTORY.md`；
2. 把 `0072` 移植成 `patches/xnu/` 下的一个补丁并在 QEMU 里确认不回归；
3. 真机验证 M1（只要 `lsusb` 能看到新设备就算过）。
