#!/usr/bin/env python3
"""Look up symbols in an iOS dyld shared cache local-symbol table.

The modern cache keeps framework code in dyld_shared_cache_arm64 and its
subcaches. The sibling .symbols file contains the stripped Mach-O names and
addresses needed to disassemble framework implementations. This is a
read-only parser for dyld_cache_local_symbols_info.
"""

import argparse
import pathlib
import struct
import sys


DYLD_CACHE_MAGIC = b"dyld_v1"
LOCAL_SYMBOLS_OFFSET_FIELD = 0x48
LOCAL_SYMBOLS_INFO = struct.Struct("<6I")
NLIST_64 = struct.Struct("<IBBHQ")


def local_symbols(data):
    local_offset = struct.unpack_from("<Q", data, LOCAL_SYMBOLS_OFFSET_FIELD)[0]
    if not local_offset:
        return None
    return (
        local_offset,
        LOCAL_SYMBOLS_INFO.unpack_from(data, local_offset),
    )


def symbol_name(strings, index):
    if index >= len(strings):
        return None
    end = strings.find(b"\0", index)
    if end < 0:
        return None
    return strings[index:end].decode("utf-8", "replace")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("symbols", type=pathlib.Path)
    parser.add_argument(
        "names",
        nargs="+",
        help="exact symbol name, or a substring when --contains is used",
    )
    parser.add_argument(
        "--contains",
        action="store_true",
        help="match every symbol containing one of the requested names",
    )
    args = parser.parse_args()

    data = args.symbols.read_bytes()
    if len(data) < 0x200 or not data.startswith(DYLD_CACHE_MAGIC):
        parser.error("not a dyld cache symbols file")

    local = local_symbols(data)
    if local is None:
        parser.error("cache has no local-symbols table")
    local_offset, info = local
    nlist_offset, nlist_count, strings_offset, strings_size, _, _ = info
    nlist_start = local_offset + nlist_offset
    strings_start = local_offset + strings_offset
    strings = data[strings_start : strings_start + strings_size]
    if nlist_start + nlist_count * NLIST_64.size > len(data):
        parser.error("invalid local-symbol nlist range")

    hits = 0
    for index in range(nlist_count):
        strx, n_type, _, _, value = NLIST_64.unpack_from(
            data, nlist_start + index * NLIST_64.size
        )
        name = symbol_name(strings, strx)
        if name is None:
            continue
        matches = (
            any(needle in name for needle in args.names)
            if args.contains
            else name in args.names
        )
        if not matches:
            continue
        print(f"{value:#018x} {n_type:#04x} {name}")
        hits += 1

    if not hits:
        print("no matching symbols", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
