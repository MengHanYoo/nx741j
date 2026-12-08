#!/usr/bin/env python3
"""Add NXF root-probe breadcrumbs around setconf()/IOFindBSDRoot() (idempotent).

Step 1 of docs/HANDOVER-2026-12-06.md: the device stops at "NXS: 7/8" and the
UFS driver's own "sweet_ufs_rootdev entered" line never shows, which is only an
inference that IOFindBSDRoot() was reached. These markers make the location
unambiguous:

  NXF: bsd_init pre-setconf      -- printf() right before setconf()
  NXF: root probe ...           -- IOFindBSDRoot() entry: name/args/wants/hook
  NXF: calling hook ...         -- immediately before sweet_ufs_rootdev()
  NXF: hook returned ...        -- its return value and dev_t
  NXF: gIOBSD wait start        -- before the 30 s gIOBSD resource stall

Usage:
    python3 scripts/apply-nx741j-rootprobe-markers.py <path-to-xnu-work-tree>

Remove with `--revert` before shipping anything that is not a bring-up build.
"""

import pathlib
import sys

RP = "NXF:"

IOKIT_PROBE = (
    '\tprintf("' + RP + ' root probe name=%s args=%s want=%d hook=%d\\n",\n'
    '\t    rootName ? rootName : "(null)",\n'
    '\t    bootArgs ? bootArgs : "(null)",\n'
    '\t    wantsUfsRoot ? 1 : 0,\n'
    '\t    sweet_ufs_rootdev ? 1 : 0);\n'
)

HOOK_ENTER = '\t\tprintf("' + RP + ' calling hook\\n");\n'
HOOK_EXIT = (
    '\t\tint hook_rc = sweet_ufs_rootdev(&hook_dev);\n'
    '\t\tprintf("' + RP + ' hook returned %d dev %d\\n", hook_rc, (int)hook_dev);\n'
)

GIOBSD_PROBE = '\tprintf("' + RP + ' gIOBSD wait start\\n");\n'

BSDDINIT_PROBE = '\tprintf("' + RP + ' bsd_init pre-setconf\\n");\n'


def patch_iokit(tree: pathlib.Path, revert: bool) -> str:
    path = tree / "iokit/bsddev/IOKitBSDInit.cpp"
    text = path.read_text()
    changed = []

    anchor = "\tif (sweet_ufs_rootdev && wantsUfsRoot) {\n\t\tdev_t hook_dev = 0;\n"

    if revert:
        for frag in (IOKIT_PROBE, HOOK_ENTER, HOOK_EXIT, GIOBSD_PROBE):
            if frag in text:
                text = text.replace(frag, "", 1)
                changed.append(frag.strip().splitlines()[0])
        restored = "\t\tif (sweet_ufs_rootdev(&hook_dev) == 0) {\n"
        if "\t\tif (hook_rc == 0) {\n" in text:
            text = text.replace("\t\tif (hook_rc == 0) {\n", restored, 1)
            changed.append("hook call restored")
    else:
        if anchor not in text:
            return "IOKitBSDInit.cpp: ANCHOR MISSING (hook block)"
        if RP not in text:
            new = (
                IOKIT_PROBE + "\n"
                + anchor
                + HOOK_ENTER
                + HOOK_EXIT
                + "\t\tif (hook_rc == 0) {\n"
                "\t\t\t*root = hook_dev;\n"
            )
            text = text.replace(
                anchor
                + "\t\tif (sweet_ufs_rootdev(&hook_dev) == 0) {\n"
                "\t\t\t*root = hook_dev;\n",
                new,
                1,
            )
            changed.append("root probe + hook prints")
        gio_anchor = "\tmatching = IOService::serviceMatching(gIOResourcesKey);\n"
        if GIOBSD_PROBE not in text:
            if gio_anchor not in text:
                return "IOKitBSDInit.cpp: ANCHOR MISSING (gIOResources)"
            text = text.replace(gio_anchor, GIOBSD_PROBE + "\n" + gio_anchor, 1)
            changed.append("gIOBSD wait print")

    if changed:
        path.write_text(text)
        return "IOKitBSDInit.cpp: " + ", ".join(changed)
    return "IOKitBSDInit.cpp: already in requested state"


def patch_bsd_init(tree: pathlib.Path, revert: bool) -> str:
    path = tree / "bsd/kern/bsd_init.c"
    text = path.read_text()
    anchor = '\tbsd_init_kprintf("calling setconf\\n");\n'
    if revert:
        if BSDDINIT_PROBE in text:
            path.write_text(text.replace(BSDDINIT_PROBE, "", 1))
            return "bsd_init.c: probe removed"
        return "bsd_init.c: nothing to remove"
    if BSDDINIT_PROBE in text:
        return "bsd_init.c: already applied"
    if anchor not in text:
        return "bsd_init.c: ANCHOR MISSING (calling setconf)"
    text = text.replace(anchor, BSDDINIT_PROBE + anchor, 1)
    path.write_text(text)
    return "bsd_init.c: pre-setconf print added"


START_EXIT = (
    '\tprintf("' + RP + '2 started %s ok=%d\\n",\n'
    '\t    service->getMetaClass()->getClassName(), ok ? 1 : 0);\n'
)


# Mount-retry cap (2026-12-07). bsd_init loops on vfs_mountroot() forever, so a
# failing root mount reprints the same sixty lines and scrolls the UFS verdict
# off the 168-line console before anyone can photograph it. Two attempts are
# enough to prove a failure is deterministic; then stop with a readable banner
# and a panic the screenshot can catch.
MOUNT_COUNTER_DECL = '\tint nx741j_mount_attempts = 0;\n\t/* Mount the root file system. */\n'
MOUNT_COUNTER_ANCHOR = '\t/* Mount the root file system. */\n'
MOUNT_CAP = (
    '\t\tif (++nx741j_mount_attempts >= 2) {\n'
    '\t\t\tprintf("NX741J: giving up after %d mount attempts (errno = %d)\\n",\n'
    '\t\t\t    nx741j_mount_attempts, err);\n'
    '\t\t\tpanic("NX741J: no root after %d attempts, errno %d",\n'
    '\t\t\t    nx741j_mount_attempts, err);\n'
    '\t\t}\n'
)
MOUNT_CAP_ANCHOR = '\t\tprintf("cannot mount root, errno = %d\\n", err);\n'


def patch_mount_cap(tree: pathlib.Path, revert: bool) -> str:
    path = tree / "bsd/kern/bsd_init.c"
    text = path.read_text()
    if revert:
        removed = []
        if MOUNT_CAP in text:
            text = text.replace(MOUNT_CAP, "", 1)
            removed.append("cap")
        if MOUNT_COUNTER_DECL in text:
            text = text.replace(MOUNT_COUNTER_DECL, "\t/* Mount the root file system. */\n", 1)
            removed.append("counter")
        if removed:
            path.write_text(text)
            return "bsd_init.c: mount-retry cap removed (" + ", ".join(removed) + ")"
        return "bsd_init.c: mount-retry cap not present"
    if MOUNT_CAP in text and MOUNT_COUNTER_DECL in text:
        return "bsd_init.c: mount-retry cap already applied"
    if MOUNT_COUNTER_ANCHOR not in text:
        return "bsd_init.c: ANCHOR MISSING (mount loop comment)"
    if MOUNT_CAP_ANCHOR not in text:
        return "bsd_init.c: ANCHOR MISSING (cannot mount root)"
    text = text.replace(MOUNT_COUNTER_ANCHOR, MOUNT_COUNTER_DECL, 1)
    text = text.replace(MOUNT_CAP_ANCHOR, MOUNT_CAP_ANCHOR + MOUNT_CAP, 1)
    path.write_text(text)
    return "bsd_init.c: mount-retry cap added (panic after 2 attempts)"


# HFS registration (2026-12-07). The kernel now links bsd/sweet_hfs, but a built-in
# filesystem only joins the vfs list through vfs_fsadd(), which the HFS port does inside
# sweet_hfs_register(). Nothing called it, so vfs_mountroot had no HFS entry and returned
# ENODEV on the HFSX root image.
HFS_REG = (
    '\t/* HFS is built in: register it like its kext would, before mounting root. */\n'
    '\textern void sweet_hfs_register(void);\n'
    '\tsweet_hfs_register();\n'
)
HFS_ANCHOR = '\tvfsinit();\n'


def patch_hfs_register(tree: pathlib.Path, revert: bool) -> str:
    path = tree / "bsd/kern/bsd_init.c"
    text = path.read_text()
    if revert:
        if HFS_REG in text:
            path.write_text(text.replace(HFS_REG, "", 1))
            return "bsd_init.c: HFS registration removed"
        return "bsd_init.c: no HFS registration present"
    if HFS_REG in text:
        return "bsd_init.c: HFS registration already applied"
    if HFS_ANCHOR not in text:
        return "bsd_init.c: ANCHOR MISSING (vfsinit)"
    text = text.replace(HFS_ANCHOR, HFS_ANCHOR + HFS_REG, 1)
    path.write_text(text)
    return "bsd_init.c: sweet_hfs_register() added after vfsinit()"


def patch_ioservice(tree: pathlib.Path, revert: bool) -> str:
    """Print when IOService::start() returns for a probed service.

    IOService::start() (the stub) prints on entry only, and a real kext override
    prints nothing at all, so a hang inside IOHDIXController::start() and a hang
    right after it look identical. This marker is at the call site instead.
    """
    path = tree / "iokit/Kernel/IOService.cpp"
    text = path.read_text()
    anchor = "\tok = service->start(this);\n"
    if revert:
        if START_EXIT in text:
            path.write_text(text.replace(START_EXIT, "", 1))
            return "IOService.cpp: start-exit probe removed"
        return "IOService.cpp: nothing to remove"
    if START_EXIT in text:
        return "IOService.cpp: already applied"
    if anchor not in text:
        return "IOService.cpp: ANCHOR MISSING (ok = service->start)"
    text = text.replace(anchor, anchor + START_EXIT, 1)
    path.write_text(text)
    return "IOService.cpp: start-exit probe added"


def main() -> int:
    args = [a for a in sys.argv[1:] if a != "--revert"]
    revert = "--revert" in sys.argv[1:]
    if len(args) != 1:
        print(__doc__)
        return 2
    tree = pathlib.Path(args[0])
    if not (tree / "osfmk").is_dir():
        print(f"{tree} does not look like an XNU tree")
        return 2
    for fn in (patch_iokit, patch_bsd_init, patch_hfs_register, patch_mount_cap, patch_ioservice):
        print(fn(tree, revert))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
