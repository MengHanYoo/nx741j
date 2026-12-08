#!/usr/bin/env python3
"""Assert the QEMU evidence of one kernel run, so the gate is not eyeballed.

The AGENTS gate asserts three firmware markers (UNIXNU: BootEntry, MARK #29,
QEMU: EBS ok). For our own kernel runs the equivalent is: the boot reaches the
root-device wait, and every breadcrumb we deliberately added is present. A run
that loses a marker has regressed somewhere earlier, even when it still ends on
the same line.

Usage:
    python3 scripts/check-qemu-evidence.py out/proven-route/qemu-nxf5/fb.txt \
        --expect "NXF: bsd_init pre-setconf" \
        --expect "NXF: root probe" \
        --expect "NXF: calling hook" \
        --expect "NXF: hook returned" \
        --expect "NXF: gIOBSD wait start" \
        --anti "panic" --anti "Synchronous Exception"

Exit codes: 0 all good, 1 a check failed, 2 usage/path problem.
"""

import argparse
import pathlib
import sys


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("fb", help="decoded framebuffer text (fb.txt)")
    ap.add_argument("--expect", action="append", default=[], metavar="TEXT",
                    help="substring that must appear at least once (repeatable)")
    ap.add_argument("--anti", action="append", default=[], metavar="TEXT",
                    help="substring that must NOT appear (repeatable)")
    ap.add_argument("--min-lines", type=int, default=0,
                    help="minimum number of non-empty lines")
    ap.add_argument("--tail", default=None, metavar="TEXT",
                    help="substring that must appear in the last 3 non-empty lines")
    args = ap.parse_args()

    path = pathlib.Path(args.fb)
    try:
        text = path.read_text(errors="replace")
    except OSError as error:
        print("cannot read %s: %s" % (path, error))
        return 2

    lines = [ln for ln in text.splitlines() if ln.strip()]
    failures = []

    if len(lines) < args.min_lines:
        failures.append("only %d non-empty lines, expected >= %d"
                        % (len(lines), args.min_lines))

    for needle in args.expect:
        if needle not in text:
            failures.append("missing marker: %r" % needle)

    for needle in args.anti:
        if needle in text:
            failures.append("forbidden text present: %r" % needle)

    if args.tail:
        tail = "\n".join(lines[-3:])
        if args.tail not in tail:
            failures.append("tail does not contain %r (tail: %r)"
                            % (args.tail, tail.replace("\n", " | ")))

    print("%s: %d non-empty lines" % (path.name, len(lines)))
    if failures:
        print("FAIL")
        for f in failures:
            print("  - " + f)
        return 1
    print("PASS: %d markers, %d anti-markers" % (len(args.expect), len(args.anti)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
