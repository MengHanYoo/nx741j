#!/usr/bin/env python3
"""Compare physical app bundles, LaunchServices stores and SpringBoard state."""

import argparse
import json
import pathlib
import plistlib


def bundle_id(app):
    try:
        info = plistlib.loads((app / "Info.plist").read_bytes())
    except Exception:
        return None
    value = info.get("CFBundleIdentifier")
    return value if isinstance(value, str) else None


def app_map(directory):
    if not directory.is_dir():
        return {}
    result = {}
    for app in sorted(directory.glob("*.app")):
        identifier = bundle_id(app)
        if identifier:
            result[identifier] = app.name
    return result


def plist_identifiers(value):
    if isinstance(value, str):
        if "." in value and "/" not in value:
            yield value
    elif isinstance(value, dict):
        for child in value.values():
            yield from plist_identifiers(child)
    elif isinstance(value, list):
        for child in value:
            yield from plist_identifiers(child)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    args = parser.parse_args()
    root = args.root.resolve()

    direct = app_map(root / "Applications")
    staged = app_map(root / "private/var/staged_system_apps")
    placeholders = app_map(root / "System/Library/AppPlaceholders")
    expected = set(direct) | set(staged)

    stores = {}
    for path in sorted(root.glob("private/var/**/*LaunchServices*.csstore")):
        data = path.read_bytes()
        stores[path.relative_to(root).as_posix()] = {
            identifier: (
                identifier.encode() in data
                or identifier.encode("utf-16-le") in data
            )
            for identifier in expected
        }

    icon_state_path = (
        root / "private/var/mobile/Library/SpringBoard/IconState.plist"
    )
    icon_identifiers = []
    if icon_state_path.is_file():
        icon_identifiers = sorted(
            set(plist_identifiers(plistlib.loads(icon_state_path.read_bytes())))
        )

    report = {
        "direct_app_count": len(direct),
        "staged_app_count": len(staged),
        "placeholder_count": len(placeholders),
        "expected_identifier_count": len(expected),
        "icon_state_exists": icon_state_path.is_file(),
        "icon_identifier_count": len(icon_identifiers),
        "icon_identifiers": icon_identifiers,
        "stores": {},
    }
    for store, membership in stores.items():
        found = sorted(identifier for identifier, present in membership.items() if present)
        missing = sorted(identifier for identifier, present in membership.items() if not present)
        report["stores"][store] = {
            "found_count": len(found),
            "missing_count": len(missing),
            "found": found,
            "missing": missing,
        }
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
