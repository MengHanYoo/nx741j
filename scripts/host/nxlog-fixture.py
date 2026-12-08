#!/usr/bin/env python3
"""Build a synthetic NXLOG region for testing the persistent log reader/writer format.

The kernel writer (Route A patch) and scripts/read-route-log.py --log-region share this
layout; producing a fixture lets the host side be verified before the device is touched.

Usage:
  nxlog-fixture.py --out /tmp/nxlog-region.bin [--size-mib 4] [--panic]
"""
import argparse
import hashlib
import struct
import time

NXLG_MAGIC = b"NXLG"
NXLG_VERSION = 1
NXLG_HEADER_BYTES = 4096
NXLG_COMPLETE = 0xA5A5C0DE


def build(size_mib=4, cmdline="debug=0xc serial=3 rd=ufsroot0", panic=False,
          kernel_sha=b"\x11" * 32, boot_id=0x2026_1206_1600_0000):
    size = size_mib * 1024 * 1024
    data = bytearray(size)
    data[0:4] = NXLG_MAGIC
    struct.pack_into("<III", data, 4, NXLG_VERSION, NXLG_HEADER_BYTES, NXLG_HEADER_BYTES)
    struct.pack_into("<Q", data, 16, boot_id)
    data[24:56] = kernel_sha
    enc = cmdline.encode()[:960]
    struct.pack_into("<I", data, 56, len(enc))
    data[60:60 + len(enc)] = enc

    at = NXLG_HEADER_BYTES
    ticks = 1_000_000
    lines = ["[boot] NXLOG writer up", "[boot] root mounted", "[boot] launchd started"]
    if panic:
        lines += ["panic(cpu 0 caller 0xfffffff0072a10ec): test panic",
                  "Debugger message: panic", "Kernel slide: 0x0"]
    for text in lines:
        raw = text.encode()
        struct.pack_into("<IHHQ", data, at, len(raw), 3, 0, ticks)
        data[at + 16:at + 16 + len(raw)] = raw
        at += 16 + len(raw)
        ticks += 250_000
    struct.pack_into("<II", data, 0x400, NXLG_COMPLETE, len(lines))
    return bytes(data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--size-mib", type=int, default=4)
    ap.add_argument("--cmdline", default="debug=0xc serial=3 rd=ufsroot0")
    ap.add_argument("--panic", action="store_true")
    ap.add_argument("--kernel", default="")
    a = ap.parse_args()
    sha = hashlib.sha256(open(a.kernel, "rb").read()).digest() if a.kernel else b"\x11" * 32
    payload = build(a.size_mib, a.cmdline, a.panic, sha,
                    boot_id=int(time.time() * 1_000_000))
    open(a.out, "wb").write(payload)
    print(f"wrote {a.out} ({len(payload)} bytes) panic={a.panic}")


if __name__ == "__main__":
    main()
