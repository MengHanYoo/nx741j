#!/usr/bin/env python3
"""Report drift between the documented device repo and the one the build uses.

`./unixnu build kernel` is run from the framework checkout with
`-D ../UniXNU-nx741j`, i.e. it reads the device repo that sits *next to* the
framework checkout. On this machine that is the WSL copy

    /opt/work/nx741j-build/UniXNU-nx741j

while the git-tracked repository everyone edits is

    E:\\default-workspace\\z80u-collect\\repos\\UniXNU-nx741j

They have diverged (board.toml, patches/xnu/series, feeds.toml, ...). Editing the
wrong one changes nothing in the built image and produces a confusing "I fixed it
but nothing changed" round. Run this before and after any config change.

Usage:
    python3 scripts/check-device-repo-drift.py [--tracked PATH] [--build PATH]
    python3 scripts/check-device-repo-drift.py --strict     # exit 1 on drift

Exit codes: 0 no drift (or drift reported without --strict), 1 drift with --strict,
2 usage/path problem.
"""

import argparse
import hashlib
import pathlib
import sys

DEFAULT_TRACKED = "E:/default-workspace/z80u-collect/repos/UniXNU-nx741j"

# The files whose divergence actually changes a build. Sources under package/ are
# read from the tracked repo by install-*.py, so they are listed as informational.
BUILD_INPUTS = [
    "board.toml",
    "feeds.toml",
    "unixnu.lock",
    "proprietary-files.txt",
    "porting.toml",
    "configs/nx741j_defconfig",
    "patches/xnu/series",
]
INFO_INPUTS = [
    "package/sweet-ufs/sweet_ufs.c",
]


def digest(path: pathlib.Path):
    try:
        return hashlib.sha256(path.read_bytes()).hexdigest()
    except OSError:
        return None


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tracked", default=DEFAULT_TRACKED,
                    help="git-tracked device repo (default: %(default)s)")
    ap.add_argument("--build", default=None,
                    help="device repo the build reads (default: WSL copy)")
    ap.add_argument("--strict", action="store_true", help="exit 1 when drift exists")
    args = ap.parse_args()

    tracked = pathlib.Path(args.tracked)
    build = pathlib.Path(args.build) if args.build else pathlib.Path(
        "/opt/work/nx741j-build/UniXNU-nx741j")

    if not tracked.is_dir():
        print("tracked repo not found: %s" % tracked)
        return 2
    if not build.is_dir():
        print("build repo not found: %s" % build)
        print("pass --build PATH if the framework lives elsewhere")
        return 2

    drift = []
    rows = []
    for name in BUILD_INPUTS + INFO_INPUTS:
        a, b = digest(tracked / name), digest(build / name)
        kind = "build" if name in BUILD_INPUTS else "info"
        if a == b:
            state = "same"
        elif a is None:
            state = "only-in-build"
        elif b is None:
            state = "only-in-tracked"
        else:
            state = "DIFFERS"
        if state == "DIFFERS" and kind == "build":
            drift.append(name)
        rows.append((kind, name, state, a, b))

    print("tracked: %s" % tracked)
    print("build  : %s" % build)
    print()
    print("%-5s %-32s %-16s %s" % ("kind", "file", "state", "tracked / build sha16"))
    for kind, name, state, a, b in rows:
        print("%-5s %-32s %-16s %s / %s" % (
            kind, name, state,
            (a or "-")[:16], (b or "-")[:16]))

    print()
    if drift:
        print("DRIFT in build inputs: %s" % ", ".join(drift))
        print("The image is built from the *build* copy. Either edit that copy, or")
        print("copy the tracked files over it before building, and say which in the log.")
        return 1 if args.strict else 0
    print("no drift in build inputs")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
