#!/usr/bin/env python3
"""Inspect Objective-C method metadata in a thin Mach-O.

iOS 16 binaries use relative-method lists, which llvm-objdump does not name
when the symbol table is stripped. This read-only helper resolves the class,
method-list and selector metadata directly so the implementation can then be
disassembled with llvm-objdump --start-address/--stop-address.
"""

import argparse
import pathlib
import struct


FAT_MAGIC = 0xCAFEBABE
MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
RELATIVE_METHOD_LIST = 0x80000000


class MachO:
    def __init__(self, data):
        self.data = data
        if len(data) < 32 or struct.unpack_from("<I", data)[0] != MH_MAGIC_64:
            raise ValueError("expected a thin little-endian 64-bit Mach-O")
        self.sections = []
        self.image_base = None
        ncmds = struct.unpack_from("<I", data, 16)[0]
        offset = 32
        for _ in range(ncmds):
            command, size = struct.unpack_from("<II", data, offset)
            if command == LC_SEGMENT_64:
                segment = self.cstring(offset + 8)[:16].rstrip("\0")
                if segment == "__TEXT" and self.image_base is None:
                    self.image_base = struct.unpack_from("<Q", data, offset + 24)[0]
                section_count = struct.unpack_from("<I", data, offset + 64)[0]
                section_offset = offset + 72
                for index in range(section_count):
                    at = section_offset + index * 80
                    name = self.cstring(at)[:16].rstrip("\0")
                    segment = self.cstring(at + 16)[:16].rstrip("\0")
                    address, section_size, file_offset = struct.unpack_from(
                        "<QQI", data, at + 32
                    )
                    self.sections.append(
                        (segment, name, address, section_size, file_offset)
                    )
            if size < 8:
                raise ValueError("invalid Mach-O load command")
            offset += size

    def cstring(self, offset):
        end = self.data.find(b"\0", offset)
        if end < 0:
            raise ValueError(f"unterminated string at {offset:#x}")
        return self.data[offset:end].decode("utf-8", "replace")

    def section(self, segment, name):
        for item in self.sections:
            if item[0] == segment and item[1] == name:
                return item
        raise ValueError(f"missing section {segment},{name}")

    def virtual_to_offset(self, address):
        for _, _, vmaddr, size, fileoff in self.sections:
            if vmaddr <= address < vmaddr + size:
                return fileoff + address - vmaddr
        # iOS arm64 executables and dylibs are linked at 0x100000000 even
        # though their file-backed section VMAs are relative to that base.
        linked_address = address - 0x100000000
        if linked_address != address:
            for _, _, vmaddr, size, fileoff in self.sections:
                if vmaddr <= linked_address < vmaddr + size:
                    return fileoff + linked_address - vmaddr
        linked_address = address & 0xFFFFFFFFFFFF
        for _, _, vmaddr, size, fileoff in self.sections:
            if vmaddr <= linked_address < vmaddr + size:
                return fileoff + linked_address - vmaddr
        raise ValueError(f"address {address:#x} is not file-backed")

    def decode_pointer(self, value):
        """Decode the chained-fixup form used by stripped iOS arm64 files."""
        if value == 0:
            return 0
        candidates = [value]
        if self.image_base is not None:
            candidates.append(self.image_base + (value & 0xFFFFFFFF))
        candidates.extend((value & 0xFFFFFFFFFFFF, value & 0xFFFFFFFFF))
        for candidate in candidates:
            try:
                self.virtual_to_offset(candidate)
                return candidate
            except ValueError:
                pass
        raise ValueError(f"cannot decode chained pointer {value:#x}")

    def pointer(self, address):
        value = struct.unpack_from(
            "<Q", self.data, self.virtual_to_offset(address)
        )[0]
        return self.decode_pointer(value)

    def address_cstring(self, address):
        return self.cstring(self.virtual_to_offset(address))


def classes(macho):
    _, _, base, size, fileoff = macho.section(
        "__DATA_CONST", "__objc_classlist"
    )
    for at in range(0, size, 8):
        pointer = macho.decode_pointer(
            struct.unpack_from("<Q", macho.data, fileoff + at)[0]
        )
        data_pointer = macho.pointer(pointer + 32)
        data_pointer &= ~0x7
        name_pointer = macho.pointer(data_pointer + 24)
        name = macho.address_cstring(name_pointer)
        method_list = macho.pointer(data_pointer + 32) & 0xFFFFFFFFFFFF
        yield name, method_list


def categories(macho):
    _, _, base, size, fileoff = macho.section(
        "__DATA_CONST", "__objc_catlist"
    )
    for at in range(0, size, 8):
        category = macho.decode_pointer(
            struct.unpack_from("<Q", macho.data, fileoff + at)[0]
        )
        name_pointer = macho.pointer(category)
        name = (
            macho.address_cstring(name_pointer)
            if name_pointer
            else "<unnamed-category>"
        )
        # The category's class reference is an authenticated/indirect chained
        # fixup. Its methods are still directly file-backed.
        yield f"<category {name}>", macho.pointer(category + 16) & 0xFFFFFFFFFFFF


def methods(macho, method_list):
    if not method_list:
        return
    entry_size = struct.unpack_from(
        "<I", macho.data, macho.virtual_to_offset(method_list)
    )[0]
    relative = bool(entry_size & RELATIVE_METHOD_LIST)
    entry_size &= 0xFFFF
    count = struct.unpack_from(
        "<I", macho.data, macho.virtual_to_offset(method_list) + 4
    )[0]
    if not relative:
        raise ValueError("only relative method lists are supported")
    at = method_list + 8
    for _ in range(count):
        name_delta, types_delta, implementation_delta = struct.unpack_from(
            "<iii", macho.data, macho.virtual_to_offset(at)
        )
        selector_reference = at + name_delta
        name_pointer = macho.pointer(selector_reference) & 0xFFFFFFFFFFFF
        implementation = at + 8 + implementation_delta
        yield macho.address_cstring(name_pointer), implementation
        at += entry_size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=pathlib.Path)
    parser.add_argument(
        "selector",
        nargs="?",
        help="Objective-C selector; omit with --list to print every method",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="list every Objective-C class/category method and implementation",
    )
    args = parser.parse_args()
    if not args.list and not args.selector:
        parser.error("a selector or --list is required")
    if args.list and args.selector:
        parser.error("--list cannot be combined with a selector")
    data = args.binary.read_bytes()
    if len(data) >= 8 and struct.unpack_from(">I", data)[0] == FAT_MAGIC:
        parser.error("universal Mach-O is not supported; extract one architecture")
    macho = MachO(data)
    found = []
    for class_name, method_list in (*classes(macho), *categories(macho)):
        for selector, implementation in methods(macho, method_list):
            if args.list or selector == args.selector:
                found.append((class_name, selector, implementation))
    if args.list:
        for class_name, selector, implementation in found:
            print(f"{class_name} {selector} {implementation:#x}")
        return
    if not found:
        raise SystemExit(f"selector not found: {args.selector}")
    for class_name, _, implementation in found:
        print(f"{class_name} {args.selector} {implementation:#x}")


if __name__ == "__main__":
    main()
