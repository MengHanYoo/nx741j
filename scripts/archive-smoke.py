#!/usr/bin/env python3
"""Archive one QEMU-proven boot artifact set with a machine-readable manifest.

Usage:
    python3 scripts/archive-smoke.py <build-dir> [--tag NAME]

Copies Image, payload.bin, phone.adt, loader-boot.img and kernel.macho (when
present) into out/proven-route/smoke/<timestamp>-<tag>/ and writes manifest.json
with sha256 sizes and the ADT facts that matter during bring-up (SMP cores
described as running, apps-smmu node, log extents, kernel/ADT smoke verdict).
"""

import argparse
import hashlib
import json
import pathlib
import shutil
import time

ARTIFACTS = ("Image", "payload.bin", "phone.adt", "loader-boot.img", "kernel.macho")


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def adt_facts(adt: pathlib.Path) -> dict:
    data = adt.read_bytes()
    return {
        "size": len(data),
        "smp_running_cores": data.count(b"running"),
        "has_apps_smmu_node": data.find(b"apps-smmu") >= 0,
        "has_psci_node": data.find(b"arm,psci") >= 0,
        "has_log_extents": data.find(b"pandora-log-extents") >= 0,
        "has_ufs_node": data.find(b"sweet-ufs") >= 0,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("build_dir")
    ap.add_argument("--tag", default="smoke")
    args = ap.parse_args()

    build = pathlib.Path(args.build_dir).resolve()
    if not build.is_dir():
        print(f"{build} is not a directory")
        return 2

    stamp = time.strftime("%Y%m%d-%H%M%S")
    out = build.parent / "smoke" / f"{stamp}-{args.tag}"
    out.mkdir(parents=True, exist_ok=True)

    manifest = {"build_dir": str(build), "tag": args.tag, "created": stamp, "files": {}}
    for name in ARTIFACTS:
        src = build / name
        if not src.is_file():
            continue
        shutil.copy2(src, out / name)
        manifest["files"][name] = {"sha256": sha256(src), "size": src.stat().st_size}
        print(f"{name}: {manifest['files'][name]['sha256'][:16]}… {src.stat().st_size} B")

    if (build / "phone.adt").is_file():
        manifest["adt"] = adt_facts(build / "phone.adt")
        print("adt:", json.dumps(manifest["adt"], sort_keys=True))

    # Record which build templates produced this artifact set, so a later rebuild can
    # be compared against the exact scripts that were in play.
    repo = pathlib.Path(__file__).resolve().parent.parent
    templates = [repo / "proven-loader/build-payload.sh", repo / "proven-loader/build-posix.sh",
                 repo / "scripts/apply-nx741j-smp-root-fixes.py"]
    manifest["templates"] = {
        str(t.relative_to(repo)): sha256(t) for t in templates if t.is_file()
    }
    for name, digest in manifest["templates"].items():
        print(f"template {name}: {digest[:16]}…")

    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"archived to {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
