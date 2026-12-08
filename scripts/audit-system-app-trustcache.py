#!/usr/bin/env python3
"""Compare staged-system-app CDHashes with the payload trust caches.

This is read-only. It accepts a mounted iOS root and either raw trust-cache
payloads, IM4P trust-cache files, a DarwinBoot trust-cache bundle, or a
SWEETXNU payload containing trust caches. It never writes to the root or a
device.
"""

import argparse
import hashlib
import json
import pathlib
import plistlib
import struct


MH_MAGIC_64 = 0xFEEDFACF
LC_CODE_SIGNATURE = 0x1D
CSMAGIC_EMBEDDED_SIGNATURE = 0xFADE0CC0
CSMAGIC_CODEDIRECTORY = 0xFADE0C02
HASHES = {1: hashlib.sha1, 2: hashlib.sha256}


def cstring(data, offset):
    end = data.find(b"\0", offset)
    if end < 0:
        raise ValueError("unterminated string")
    return data[offset:end].decode("utf-8", "replace")


def im4p_payload(data):
    if b"IM4P" not in data[:32]:
        return None
    marker = data.find(b"IM4P")
    if marker < 0:
        return None
    offset = marker + 4
    values = []
    for _ in range(2):
        length = 0
        while True:
            byte = data[offset]
            offset += 1
            length = (length << 7) | (byte & 0x7F)
            if not byte & 0x80:
                break
        values.append(length)
    payload = data[offset : offset + values[1]]
    if len(payload) != values[1]:
        raise ValueError("truncated IM4P payload")
    return payload


def parse_trust_cache(data, source):
    payload = im4p_payload(data)
    if payload is not None:
        data = payload
    if len(data) < 24:
        return None
    version, = struct.unpack_from("<I", data)
    if version != 2:
        return None
    count, = struct.unpack_from("<I", data, 20)
    if len(data) != 24 + 24 * count:
        return None
    entries = {}
    for index in range(count):
        at = 24 + 24 * index
        cdhash = data[at : at + 20]
        hash_type, flags, constraint, reserved = data[at + 20 : at + 24]
        entries[cdhash] = {
            "source": source,
            "hash_type": hash_type,
            "flags": flags,
            "constraint_category": constraint,
            "reserved": reserved,
        }
    return entries


def parse_trust_cache_bundle(data, source):
    if len(data) < 4:
        return None
    count, = struct.unpack_from("<I", data)
    if not 1 <= count <= 16 or len(data) < 4 + 4 * count:
        return None
    offsets = struct.unpack_from(f"<{count}I", data, 4)
    if offsets[0] < 4 + 4 * count or offsets[0] > len(data):
        return None
    entries = {}
    for index, offset in enumerate(offsets):
        end = offsets[index + 1] if index + 1 < count else len(data)
        module = parse_trust_cache(data[offset:end], f"{source}#module{index}")
        if not module:
            return None
        entries.update(module)
    return entries


def parse_sweetxnu(data, source):
    if len(data) < 0x2A8 or data[:8] != b"SWEETXNU":
        return {}
    _, version, count = struct.unpack_from("<8sII", data)
    if version != 1 or count > 64:
        return {}
    table = 0x2A8
    if len(data) < table + 32 * count:
        return {}
    entries = {}
    for index in range(count):
        _, size, offset, stored_size = struct.unpack_from(
            f"<4Q", data, table + 32 * index
        )
        if offset + stored_size > len(data) or stored_size > size:
            continue
        module = parse_trust_cache_bundle(
            data[offset : offset + stored_size],
            f"{source}#segment{index}",
        )
        if module:
            entries.update(module)
    return entries


def cdhash(path):
    data = path.read_bytes()
    magic, _, _, _, command_count = struct.unpack_from("<5I", data)
    if magic != MH_MAGIC_64:
        raise ValueError("not a thin little-endian 64-bit Mach-O")
    offset = 32
    for _ in range(command_count):
        command, size = struct.unpack_from("<2I", data, offset)
        if command == LC_CODE_SIGNATURE:
            signature_offset, signature_size = struct.unpack_from(
                "<2I", data, offset + 8
            )
            signature = data[
                signature_offset : signature_offset + signature_size
            ]
            magic, _, count = struct.unpack_from(">3I", signature)
            if magic != CSMAGIC_EMBEDDED_SIGNATURE:
                raise ValueError("missing embedded signature")
            best = None
            for index in range(count):
                slot_type, blob_offset = struct.unpack_from(
                    ">2I", signature, 12 + 8 * index
                )
                if slot_type != 0 and not 0x1000 <= slot_type < 0x1005:
                    continue
                blob_magic, blob_length = struct.unpack_from(
                    ">2I", signature, blob_offset
                )
                if blob_magic != CSMAGIC_CODEDIRECTORY:
                    continue
                directory = signature[blob_offset : blob_offset + blob_length]
                hash_type = directory[37]
                candidate = (
                    HASHES[hash_type](directory).digest()[:20],
                    hash_type,
                )
                if best is None or hash_type > best[1]:
                    best = candidate
            if best is None:
                raise ValueError("no CodeDirectory")
            return best
        offset += size
    raise ValueError("no LC_CODE_SIGNATURE")


def app_executable(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    executable = info.get("CFBundleExecutable")
    if not isinstance(executable, str):
        return None
    path = app / executable
    return path if path.is_file() else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    parser.add_argument("trustcache", nargs="+", type=pathlib.Path)
    args = parser.parse_args()
    root = args.root.resolve()

    trust = {}
    sources = {}
    for path in args.trustcache:
        data = path.read_bytes()
        for parser_function in (
            parse_sweetxnu,
            parse_trust_cache_bundle,
            parse_trust_cache,
        ):
            entries = parser_function(data, str(path))
            if entries:
                trust.update(entries)
                sources[str(path)] = len(entries)
                break

    staged = root / "private/var/staged_system_apps"
    apps = {}
    for app in sorted(staged.glob("*.app")):
        executable = app_executable(app)
        if executable is None:
            apps[app.name] = {"error": "missing CFBundleExecutable file"}
            continue
        try:
            digest, hash_type = cdhash(executable)
        except Exception as error:
            apps[app.name] = {
                "executable": str(executable.relative_to(root)),
                "error": str(error),
            }
            continue
        entry = trust.get(digest)
        apps[app.name] = {
            "executable": str(executable.relative_to(root)),
            "cdhash": digest.hex(),
            "hash_type": hash_type,
            "trusted": entry is not None,
            "trust_source": entry["source"] if entry else None,
        }

    untrusted = sorted(name for name, value in apps.items() if not value.get("trusted"))
    report = {
        "root": str(root),
        "trustcache_sources": sources,
        "trustcache_entry_count": len(trust),
        "staged_app_count": len(apps),
        "trusted_app_count": len(apps) - len(untrusted),
        "untrusted_app_count": len(untrusted),
        "untrusted_apps": untrusted,
        "apps": apps,
    }
    print(json.dumps(report, indent=2, sort_keys=True))
    if untrusted:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
