#!/usr/bin/env python3
"""Check the framework's kit packaging templates for consistency.

The NX741J device repo has no package.sh of its own: the packaging templates live in
the UniXNU framework under kits/<kit>/package.sh. Run this before a release build to
catch drift in the contract every template must honour:

  * a shebang line
  * `set -e` (fail fast)
  * sources its kit manifest (`Kit.toml`) rather than hardcoding values
  * writes into the directory given as $1

Usage:
    python3 scripts/check-package-templates.py [framework-root]
"""

import pathlib
import sys

MARKERS = {
    "shebang": lambda t: t.startswith("#!"),
    "set -e": lambda t: "set -e" in t or "set -eu" in t or "set -euo" in t,
    "manifest": lambda t: "Kit.toml" in t or "kit.toml" in t,
    "output arg": lambda t: "$1" in t,
}


def main() -> int:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "/opt/work/nx741j-build/UniXNU")
    kits = root / "kits"
    if not kits.is_dir():
        print(f"{kits} not found")
        return 2
    templates = sorted(kits.glob("*/package.sh"))
    if not templates:
        print(f"no kit package.sh under {kits}")
        return 2
    failures = 0
    for path in templates:
        text = path.read_text(errors="replace")
        missing = [name for name, check in MARKERS.items() if not check(text)]
        if missing:
            failures += 1
            print(f"FAIL {path.relative_to(root)}: missing {', '.join(missing)}")
        else:
            print(f"ok   {path.relative_to(root)}")
    print(f"{len(templates)} template(s), {failures} failing")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
