#!/usr/bin/env python3
"""Resolve exported symbols in an image inside an iOS dyld shared cache.

The main cache records each image's address and path. This helper maps the
cached Mach-O load commands back to cache mappings, parses the export trie,
and prints exact unslid virtual addresses for requested names.
"""

import argparse
import glob
import pathlib
import struct
import sys


MH_MAGIC_64 = 0xFEEDFACF
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_EXPORTS_TRIE = 0x80000033
LC_SEGMENT_64 = 0x19


def read_uleb(data, offset):
    value = 0
    shift = 0
    while True:
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return value, offset
        shift += 7


class Cache:
    def __init__(self, path):
        self.main_path = pathlib.Path(path)
        self.files = []
        self.mappings = []
        for candidate in [path, *sorted(glob.glob(str(path) + ".*"))]:
            candidate = pathlib.Path(candidate)
            if candidate.suffix in (".symbols", ".map", ".a2s", ".cache"):
                continue
            with candidate.open("rb") as stream:
                header = stream.read(0x200)
                if not header.startswith(b"dyld_v1"):
                    continue
                mapping_offset, mapping_count = struct.unpack_from("<II", header, 0x10)
                stream.seek(mapping_offset)
                for _ in range(mapping_count):
                    address, size, file_offset, _, _ = struct.unpack(
                        "<QQQII", stream.read(32)
                    )
                    self.mappings.append(
                        (address, size, file_offset, candidate)
                    )
        with self.main_path.open("rb") as stream:
            self.main_header = stream.read(0x200)

    def read(self, address, size):
        for start, length, file_offset, path in self.mappings:
            if start <= address < start + length:
                amount = min(size, start + length - address)
                with path.open("rb") as stream:
                    stream.seek(file_offset + address - start)
                    return stream.read(amount)
        raise ValueError(f"address {address:#x} is not mapped")

    def images(self):
        offset, count = struct.unpack_from("<II", self.main_header, 0x1C0)
        if not count:
            offset, count = struct.unpack_from("<II", self.main_header, 0x18)
        for index in range(count):
            record = self.read_from_main(offset + index * 32, 32)
            address, _, _, path_offset = struct.unpack("<QQQQ", record)
            name = self.read_cstring_from_main(path_offset)
            yield address, name

    def read_from_main(self, offset, size):
        with self.main_path.open("rb") as stream:
            stream.seek(offset)
            return stream.read(size)

    def read_cstring_from_main(self, offset):
        with self.main_path.open("rb") as stream:
            stream.seek(offset)
            data = stream.read(4096)
        return data.split(b"\0", 1)[0].decode("utf-8", "replace")


def image_exports(cache, image_address, debug=False):
    header = cache.read(image_address, 32)
    magic, _, _, _, command_count, _, _, _ = struct.unpack("<8I", header)
    if magic != MH_MAGIC_64:
        raise ValueError("cached image does not start with MH_MAGIC_64")
    command_offset = image_address + 32
    export_offsets = []
    linkedit = None
    for _ in range(command_count):
        command, size = struct.unpack("<II", cache.read(command_offset, 8))
        if command in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
            values = struct.unpack("<10I", cache.read(command_offset, 48))
            export_offsets.append((values[8], values[9]))
            if debug:
                print(
                    f"LC_DYLD_INFO image={image_address:#x} "
                    f"export_off={values[8]:#x} size={values[9]:#x}",
                    file=sys.stderr,
                )
        elif command == LC_DYLD_EXPORTS_TRIE:
            data_offset, data_size = struct.unpack(
                "<II", cache.read(command_offset + 8, 8)
            )
            export_offsets.append((data_offset, data_size))
            if debug:
                print(
                    f"LC_DYLD_EXPORTS_TRIE image={image_address:#x} "
                    f"data_off={data_offset:#x} size={data_size:#x}",
                    file=sys.stderr,
                )
        elif command == LC_SEGMENT_64:
            command_data = cache.read(command_offset, size)
            if command_data[8:24].rstrip(b"\0") == b"__LINKEDIT":
                vmaddr = struct.unpack_from("<Q", command_data, 24)[0]
                file_offset = struct.unpack_from("<Q", command_data, 40)[0]
                linkedit = (vmaddr, file_offset)
                if debug:
                    print(
                        f"__LINKEDIT vmaddr={vmaddr:#x} fileoff={file_offset:#x}",
                        file=sys.stderr,
                    )
        command_offset += size
    if not export_offsets:
        return {}

    candidates = []
    for export_offset, export_size in export_offsets:
        if not export_size:
            continue
        candidates.append((image_address + export_offset, export_size))
        if export_offset >= 0x180000000:
            candidates.append((export_offset, export_size))
        if linkedit is not None:
            vmaddr, file_offset = linkedit
            candidates.append(
                (vmaddr + export_offset - file_offset, export_size)
            )

    best_exports = {}

    def parse_trie(trie):
        exports = {}

        def walk(node_offset, prefix):
            terminal_size, cursor = read_uleb(trie, node_offset)
            if terminal_size:
                terminal_end = cursor + terminal_size
                flags, value_cursor = read_uleb(trie, cursor)
                if not flags & 0x08:
                    address, _ = read_uleb(trie, value_cursor)
                    exports[prefix] = image_address + address
                cursor = terminal_end
            if cursor >= len(trie):
                return
            child_count = trie[cursor]
            cursor += 1
            for _ in range(child_count):
                end = trie.find(b"\0", cursor)
                if end < 0:
                    raise ValueError("unterminated export-trie edge")
                edge = trie[cursor:end].decode("utf-8", "replace")
                child_offset, cursor = read_uleb(trie, end + 1)
                walk(child_offset, prefix + edge)

        walk(0, "")
        return exports

    for candidate, export_size in candidates:
        if debug:
            print(
                f"export candidate {candidate:#x} size={export_size:#x}",
                file=sys.stderr,
            )
        try:
            data = cache.read(candidate, export_size)
        except ValueError:
            continue
        if len(data) != export_size:
            continue
        try:
            exports = parse_trie(data)
        except (IndexError, ValueError):
            continue
        if debug:
            print(f"export count={len(exports)}", file=sys.stderr)
        if len(exports) > len(best_exports):
            best_exports = exports
    return best_exports


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=pathlib.Path)
    parser.add_argument(
        "image",
        help="exact image path, a suffix such as InstalledContentLibrary, or *",
    )
    parser.add_argument("names", nargs="*", help="export names to print")
    parser.add_argument("--list-images", action="store_true")
    parser.add_argument("--debug", action="store_true")
    args = parser.parse_args()
    cache = Cache(args.cache)
    available = list(cache.images())
    if args.list_images:
        print(f"count {len(available)}")
        for address, name in available:
            print(f"{address:#018x} {name}")
        return 0
    images = [
        (address, name)
        for address, name in available
        if args.image == "*"
        or name == args.image
        or name.endswith("/" + args.image)
    ]
    if not images:
        sample = ", ".join(name for _, name in available[:8])
        parser.error(f"image not found in shared cache ({len(available)} images: {sample})")
    wanted = set(args.names)
    hits = 0
    for address, name in images:
        print(f"image {address:#x} {name}")
        for symbol, symbol_address in sorted(
            image_exports(cache, address, args.debug).items(),
            key=lambda item: item[1],
        ):
            if wanted and symbol not in wanted and symbol.lstrip("_") not in wanted:
                continue
            print(f"{symbol_address:#018x} {symbol}")
            hits += 1
    return 0 if hits or not wanted else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (IndexError, OSError, struct.error, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
