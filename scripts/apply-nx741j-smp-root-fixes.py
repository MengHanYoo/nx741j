#!/usr/bin/env python3
"""Durable bring-up fixes for the NX741J kernel tree (idempotent).

These are the edits that took the local kernel from "hangs right after display init"
to "reaches the UFS root device". They were first made directly in the build work
tree (`.cache/xnu-work`), which a clean rebuild does not reproduce, so keep them
here and run this script after the XNU sources are prepared:

    python3 scripts/apply-nx741j-smp-root-fixes.py <path-to-xnu-work-tree>

Fixes:
1. osfmk/kern/startup.c — publish machine_info.max_cpus before kperf_init_early().
   There is no AppleARMPE kext on this platform, so nothing else calls
   ml_set_max_cpus() and kperf's ml_wait_max_cpus() waits forever.
2. iokit/bsddev/IOKitBSDInit.cpp — let IOFindBSDRoot() resolve an rd=ufsroot* root
   through the driver's BSD hook. The port registers a bdevsw, not an IOMedia, so
   the IOKit match would never complete.
3. iokit/Kernel/arm/AppleARMSMP.cpp — tolerate a missing IOPMGR instead of
   dereferencing NULL during secondary-CPU bring-up.
"""

import pathlib
import sys


def patch_startup(tree: pathlib.Path) -> str:
    path = tree / "osfmk/kern/startup.c"
    text = path.read_text()
    if "ml_set_max_cpus(machine_info.max_cpus)" in text:
        return "startup.c: already applied"
    old = "\tvm_set_restrictions(machine_info.max_cpus);"
    new = (
        "\tvm_set_restrictions(machine_info.max_cpus);\n"
        "\t/* No AppleARMPE on this platform: publish the CPU count that\n"
        "\t * kperf_init_early() -> ml_wait_max_cpus() waits for. */\n"
        "\tml_set_max_cpus(machine_info.max_cpus);\n"
        '\tprintf("NX741J: published max_cpus %u\\n", ml_wait_max_cpus());'
    )
    if old not in text:
        return "startup.c: ANCHOR MISSING"
    path.write_text(text.replace(old, new, 1))
    return "startup.c: max_cpus published"


def patch_iokit_root(tree: pathlib.Path) -> str:
    path = tree / "iokit/bsddev/IOKitBSDInit.cpp"
    text = path.read_text()
    if "sweet_ufs_rootdev" in text:
        return "IOKitBSDInit.cpp: already applied"
    anchor = "{\n\tmach_timespec_t     t;"
    probe = (
        "{\n"
        "\t/* The port has no IOKit block-device publisher for its root; the BSD\n"
        "\t * driver registers a bdevsw instead. Ask it before waiting on IOKit. */\n"
        "\textern int sweet_ufs_rootdev(dev_t * dev) __attribute__((weak));\n"
        "\textern char * PE_boot_args(void);\n"
        "\tchar * bootArgs = PE_boot_args();\n"
        "\tif (sweet_ufs_rootdev && bootArgs && rootName &&\n"
        '\t    (strncmp(rootName, "ufsroot", 7) == 0 || index_of(bootArgs, "rd=ufsroot")))\n'
        "\t{\n"
        "\t\tdev_t hook_dev = 0;\n"
        "\t\tif (sweet_ufs_rootdev(&hook_dev) == 0) {\n"
        "\t\t\t*root = hook_dev;\n"
        "\t\t\t*oflags = 0;\n"
        "\t\t\treturn KERN_SUCCESS;\n"
        "\t\t}\n"
        "\t}\n"
        "\tmach_timespec_t     t;"
    )
    if anchor not in text:
        return "IOKitBSDInit.cpp: ANCHOR MISSING"
    text = text.replace(anchor, probe, 1)
    helper = (
        "static bool\n"
        'index_of(const char *haystack, const char *needle)\n'
        "{\n"
        "\tif (haystack == nullptr || needle == nullptr) {\n"
        "\t\treturn false;\n"
        "\t}\n"
        "\tfor (const char *p = haystack; *p; p++) {\n"
        "\t\tconst char *a = p;\n"
        "\t\tconst char *b = needle;\n"
        "\t\twhile (*a && *b && *a == *b) {\n"
        "\t\t\ta++;\n"
        "\t\t\tb++;\n"
        "\t\t}\n"
        '\t\tif (*b == \'\\0\') {\n'
        "\t\t\treturn true;\n"
        "\t\t}\n"
        "\t}\n"
        "\treturn false;\n"
        "}\n\n"
    )
    marker = "kern_return_t\nIOFindBSDRoot("
    if marker not in text:
        return "IOKitBSDInit.cpp: IOFindBSDRoot not found"
    text = text.replace(marker, helper + marker, 1)
    path.write_text(text)
    return "IOKitBSDInit.cpp: rootdev hook installed"


def patch_pmgr(tree: pathlib.Path) -> str:
    path = tree / "iokit/Kernel/arm/AppleARMSMP.cpp"
    text = path.read_text()
    guards = [
        ("\tif (enter) {\n\t\tgPMGR->enterCPUIdle(new_timeout_ticks);",
         "\tif (gPMGR == nullptr) {\n\t\treturn;\n\t}\n\tif (enter) {\n\t\tgPMGR->enterCPUIdle(new_timeout_ticks);"),
        ("\tgPMGR->updateCPUIdle(new_timeout_ticks);",
         "\tif (gPMGR != nullptr) {\n\t\tgPMGR->updateCPUIdle(new_timeout_ticks);\n\t}"),
        ("\tif (cpu_id != boot_cpu) {",
         '\tif (gPMGR == nullptr) {\n\t\tprintf("NX741J SMP: no IOPMGR; cannot release cpu %u\\n", cpu_id);\n\t\treturn KERN_SUCCESS;\n\t}\n\tif (cpu_id != boot_cpu) {'),
        ("\t\tgPMGR->initCPUIdle(&this_processor_info);",
         "\t\tif (gPMGR != nullptr) {\n\t\t\tgPMGR->initCPUIdle(&this_processor_info);\n\t\t}"),
    ]
    applied = 0
    for old, new in guards:
        if new in text:
            continue
        if old not in text:
            return "AppleARMSMP.cpp: ANCHOR MISSING"
        text = text.replace(old, new, 1)
        applied += 1
    if applied:
        path.write_text(text)
        return f"AppleARMSMP.cpp: {applied} NULL guard(s) added"
    return "AppleARMSMP.cpp: already applied"


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    tree = pathlib.Path(sys.argv[1])
    if not (tree / "osfmk").is_dir():
        print(f"{tree} does not look like an XNU tree")
        return 2
    for fn in (patch_startup, patch_iokit_root, patch_pmgr):
        print(fn(tree))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
