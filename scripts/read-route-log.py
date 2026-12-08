#!/usr/bin/env python3
"""Collect the logs a Route A boot leaves behind.

Route A has no UART and no UEFI QR exporter, so its evidence channels are:
  * the in-RAM kernel console buffer ("NXLOG1", 0x20000 bytes) that patch
    0021-console-log-capture fills - only readable from a RAM dump;
  * files the booted iOS wrote into the pinned root image, which a 9008 extent
    readback turns back into a 16 GiB image - readable here.

    read-route-log.py --image ROOT.img [--out DIR]
    read-route-log.py --ram-dump RAM.bin [--out DIR]

The image is mounted read-only; nothing is written to it. The output directory
gets <boot-id>/log.txt, the raw files it copied, and manifest.json with sizes
and SHA-256 so a run can be attached to a porting record.
"""
import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time

IMAGE_GLOBS = [
    "private/var/installd/Library/Logs/MobileInstallation/mobile_installation.log*",
    "private/var/log/*.log",
    "private/var/log/*.txt",
    "private/var/logs/*.log",
    "private/var/mobile/Library/Logs/*.log",
    "private/var/db/diagnostics/*.log",
    "Library/Logs/*.log",
    "Library/Logs/*.log.[0-9]*",
]
# Panics are counted (not copied verbatim) so a boot with a kernel panic is
# obvious in the manifest instead of hiding among the crash reports.
PANIC_GLOB = "private/var/mobile/Library/Logs/CrashReporter/Panics/*"
NXLOG_MAGIC = b"NXLOG1"
NXLOG_MAX = 0x20000


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def boot_id():
    return time.strftime("%Y%m%d-%H%M%S")


def collect_ram_dump(path, outdir):
    data = open(path, "rb").read()
    at = data.find(NXLOG_MAGIC)
    if at < 0:
        sys.exit("no NXLOG1 buffer in the dump")
    length = struct.unpack_from("<I", data, at + 8)[0]
    text = data[at + 12: at + 12 + min(length, NXLOG_MAX - 12)].decode("utf-8", "replace")
    open(os.path.join(outdir, "kernel-console.txt"), "w", encoding="utf-8").write(text)
    return {"source": "ram-dump", "offset": at, "length": length,
            "text_bytes": len(text)}


def ensure_hfsplus():
    """The WSL kernel keeps hfsplus out of tree; load the module once."""
    if b"hfsplus" in open("/proc/filesystems", "rb").read():
        return
    if subprocess.run(["modprobe", "hfsplus"], check=False).returncode == 0:
        return
    mods = __import__("glob").glob("/opt/work/wslk-*/fs/hfsplus/hfsplus.ko")
    if not mods:
        sys.exit("hfsplus is not available (modprobe failed and no /opt/work/wslk-* module)")
    subprocess.run(["insmod", "-f", sorted(mods)[-1]], check=True)


def mount_image(image, mnt):
    ensure_hfsplus()
    subprocess.run(["mount", "-o", "loop,ro,force", image, mnt], check=True)


def unmount(mnt):
    subprocess.run(["umount", mnt], check=False)


def collect_image(image, outdir):
    mnt = tempfile.mkdtemp(prefix="route-log-", dir="/opt/work")
    found = []
    panics = []
    try:
        mount_image(image, mnt)
        for pattern in IMAGE_GLOBS:
            for path in sorted(__import__("glob").glob(os.path.join(mnt, pattern))):
                rel = os.path.relpath(path, mnt)
                dest = os.path.join(outdir, rel.replace("/", "_"))
                shutil.copy2(path, dest)
                found.append({"path": rel, "bytes": os.path.getsize(path),
                              "sha256": sha256(path), "copy": os.path.basename(dest)})
        panics = sorted(os.path.relpath(p, mnt) for p in
                        __import__("glob").glob(os.path.join(mnt, PANIC_GLOB)) if os.path.isfile(p))
        if panics:
            panic_dest = os.path.join(outdir, "panics.txt")
            with open(panic_dest, "w", encoding="utf-8") as f:
                f.write("\n".join(panics) + "\n")
    finally:
        unmount(mnt)
        shutil.rmtree(mnt, ignore_errors=True)
    return {"source": "image", "image": os.path.abspath(image), "files": found,
            "panic_count": len(panics), "panics": panics}


NXLG_MAGIC = b"NXLG"
NXLG_VERSION = 1
NXLG_HEADER_BYTES = 4096
NXLG_COMPLETE = 0xA5A5C0DE


def decode_log_region(path):
    """Decode a persistent NXLOG region (see docs/A-BATCH-ANALYSIS-2026-12-06.md A1).

    Layout: 4 KiB header + text ring. Header v1:
      0x00 magic "NXLG"   0x04 version   0x08 header_bytes  0x0c text_offset
      0x10 boot_id u64    0x18 kernel_sha256[32]
      0x38 cmdline_len u32  0x3c cmdline
      0x400 complete_magic u32   0x404 messages u32
    Records: u32 len, u16 level, u16 flags, u64 abs_time, then len bytes of text.
    """
    data = open(path, "rb").read()
    if len(data) < NXLG_HEADER_BYTES or data[:4] != NXLG_MAGIC:
        raise SystemExit(f"{path}: not an NXLG region")
    version = int.from_bytes(data[4:8], "little")
    header_bytes = int.from_bytes(data[8:12], "little")
    text_offset = int.from_bytes(data[12:16], "little")
    boot = int.from_bytes(data[16:24], "little")
    kernel_sha = data[24:56].hex()
    cmd_len = min(int.from_bytes(data[56:60], "little"), 960)
    cmdline = data[60:60 + cmd_len].decode("utf-8", "replace").rstrip("\x00")
    complete = int.from_bytes(data[0x400:0x404], "little")
    messages = int.from_bytes(data[0x404:0x408], "little")
    records, at = [], max(text_offset, header_bytes)
    while at + 16 <= len(data):
        length = int.from_bytes(data[at:at + 4], "little")
        if length == 0 or length > 4096 or at + 16 + length > len(data):
            break
        level = int.from_bytes(data[at + 4:at + 6], "little")
        flags = int.from_bytes(data[at + 6:at + 8], "little")
        ticks = int.from_bytes(data[at + 8:at + 16], "little")
        text = data[at + 16:at + 16 + length].decode("utf-8", "replace")
        records.append({"level": level, "flags": flags, "abs_time": ticks, "text": text})
        at += 16 + length
    return {
        "region": os.path.abspath(path),
        "region_bytes": len(data),
        "version": version,
        "header_bytes": header_bytes,
        "boot_id": f"{boot:016x}",
        "kernel_sha256": kernel_sha,
        "cmdline": cmdline,
        "complete": complete == NXLG_COMPLETE,
        "messages": messages,
        "records": records,
    }


def collect_region(path, outdir):
    info = decode_log_region(path)
    shutil.copyfile(path, os.path.join(outdir, "nxlog-region.bin"))
    with open(os.path.join(outdir, "nxlog-text.txt"), "w", encoding="utf-8") as f:
        f.write(f"# boot_id {info['boot_id']} kernel {info['kernel_sha256']}\n")
        f.write(f"# cmdline {info['cmdline']}\n")
        for r in info["records"]:
            f.write(f"[{r['abs_time']:016x} l{r['level']} f{r['flags']}] {r['text']}\n")
    panic_lines = [r["text"] for r in info["records"] if "panic" in r["text"].lower()]
    return {"source": "region", "region": info["region"], "boot_id": info["boot_id"],
            "kernel_sha256": info["kernel_sha256"], "cmdline": info["cmdline"],
            "complete": info["complete"], "records": len(info["records"]),
            "panic_count": len(panic_lines), "panics": panic_lines[:20],
            "files": ["nxlog-region.bin", "nxlog-text.txt"]}


def main():
    ap = argparse.ArgumentParser()
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--image")
    src.add_argument("--ram-dump")
    src.add_argument("--log-region")
    ap.add_argument("--out", help="output root (default out/proven-route/logs)")
    a = ap.parse_args()

    outdir = os.path.join(a.out or os.path.join("out", "proven-route", "logs"), boot_id())
    os.makedirs(outdir, exist_ok=True)
    if a.log_region:
        info = collect_region(a.log_region, outdir)
    elif a.ram_dump:
        info = collect_ram_dump(a.ram_dump, outdir)
    else:
        info = collect_image(a.image, outdir)

    info["collected_at"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    manifest = os.path.join(outdir, "manifest.json")
    open(manifest, "w", encoding="utf-8").write(json.dumps(info, indent=2) + "\n")
    print(f"{outdir}")
    print(json.dumps(info, indent=2)[:2000])


if __name__ == "__main__":
    main()
