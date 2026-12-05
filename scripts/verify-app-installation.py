#!/usr/bin/env python3
"""Fail closed unless the mounted root is ready to retry app installation."""

import json
import pathlib
import plistlib
import sys


def identifiers(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        bundle = value.get("bundleIdentifier")
        if isinstance(bundle, str):
            yield bundle
        for child in value.values():
            yield from identifiers(child)
    elif isinstance(value, list):
        for child in value:
            yield from identifiers(child)


def bundle_id(path):
    try:
        info = plistlib.loads((path / "Info.plist").read_bytes())
    except Exception:
        return None
    result = info.get("CFBundleIdentifier")
    return result if isinstance(result, str) else None


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} MOUNTED_ROOT")
    root = pathlib.Path(sys.argv[1]).resolve()

    staged_dir = root / "private/var/staged_system_apps"
    staged = {
        identifier
        for child in staged_dir.glob("*.app")
        if child.is_dir()
        for identifier in [bundle_id(child)]
        if identifier
    }
    if len(staged) != 32:
        raise SystemExit(f"expected 32 staged apps, found {len(staged)}")

    expected = set(staged)
    camera = root / "Applications/Camera.app"
    camera_id = bundle_id(camera)
    if camera_id:
        expected.add(camera_id)
    else:
        raise SystemExit("missing Camera.app bundle identifier")

    state_path = root / "private/var/mobile/Library/SpringBoard/IconState.plist"
    state = plistlib.loads(state_path.read_bytes())
    all_identifiers = list(identifiers(state))
    unique_identifiers = set(all_identifiers)
    missing = sorted(expected - unique_identifiers)
    duplicates = sorted(
        identifier
        for identifier in expected
        if all_identifiers.count(identifier) > 1
    )
    if missing:
        raise SystemExit("IconState is missing: " + ", ".join(missing))
    if duplicates:
        raise SystemExit("IconState contains duplicates: " + ", ".join(duplicates))

    directory_report = {}
    for relative in (
        "private/var/containers/Bundle/Application",
        "private/var/containers/Data/Application",
    ):
        path = root / relative
        stat = path.stat()
        entry = {
            "exists": path.is_dir(),
            "uid": stat.st_uid,
            "gid": stat.st_gid,
            "mode": oct(stat.st_mode & 0o7777),
        }
        directory_report[relative] = entry
        if not entry["exists"] or entry["uid"] != 501 or entry["gid"] != 501:
            raise SystemExit(f"invalid application directory: {relative}: {entry}")

    marker = root / (
        "private/var/installd/Library/MobileInstallation/"
        "RoleUserMigration.plist"
    )
    if marker.exists():
        raise SystemExit("RoleUserMigration.plist still suppresses migration")

    print(
        json.dumps(
            {
                "status": "PASS",
                "staged_app_count": len(staged),
                "required_icon_count": len(expected),
                "icon_identifier_count": len(all_identifiers),
                "unique_icon_identifier_count": len(unique_identifiers),
                "application_directories": directory_report,
                "role_user_migration_marker": "removed",
            },
            indent=2,
            sort_keys=True,
        )
    )


if __name__ == "__main__":
    main()
