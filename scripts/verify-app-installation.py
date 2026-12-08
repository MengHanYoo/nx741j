#!/usr/bin/env python3
"""Fail closed unless the mounted root is ready to retry app installation."""

import json
import argparse
import pathlib
import plistlib


MIGRATION_SENTINEL = "private/var/datamigrator/migrate"
MIGRATION_SENTINEL_DIRECTORY = "private/var/datamigrator"
LAST_BUILD_FILES = (
    "private/var/installd/Library/MobileInstallation/LastBuildInfo.plist",
    "private/var/installd/Library/MobileInstallation/MigrationInfo.plist",
)
LEGACY_APPLICATION_DIRECTORY = "private/var/containers/Data/Application"
LAUNCHSERVICES_PATHS = (
    "private/var/mobile/Containers/Data/InternalDaemon/*/Library/Caches/"
    "*LaunchServices*",
    "private/var/mobile/Containers/Data/InternalDaemon/*/Library/Caches/"
    "com.apple.LaunchServices.SettingsStore.sql",
    "private/var/mobile/Library/Caches/*LaunchServices*",
    "private/var/mobile/Library/Preferences/*lsd*",
    "private/var/mobile/Library/Preferences/*LaunchServices*",
    "private/var/containers/Shared/SystemGroup/*/Library/Caches/"
    "com.apple.lsdidentifiers.plist",
)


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
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=pathlib.Path)
    parser.add_argument(
        "--fresh-start",
        action="store_true",
        help="verify a pre-LaunchServices root prepared for first boot",
    )
    args = parser.parse_args()
    root = args.root.resolve()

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
    if args.fresh_start:
        if state_path.exists():
            raise SystemExit("fresh-start root still contains IconState.plist")
        all_identifiers = []
        unique_identifiers = set()
    else:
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
        "private/var/mobile/Containers/Data/Application",
    ):
        path = root / relative
        if not path.is_dir():
            raise SystemExit(f"missing application directory: {relative}")
        stat = path.stat()
        entry = {
            "exists": True,
            "uid": stat.st_uid,
            "gid": stat.st_gid,
            "mode": oct(stat.st_mode & 0o7777),
        }
        directory_report[relative] = entry
        if not entry["exists"] or entry["uid"] != 501 or entry["gid"] != 501:
            raise SystemExit(f"invalid application directory: {relative}: {entry}")

    legacy_application = root / LEGACY_APPLICATION_DIRECTORY
    if legacy_application.is_dir() and any(legacy_application.iterdir()):
        raise SystemExit(
            "legacy Data/Application root is non-empty and is not a valid iOS path: "
            + LEGACY_APPLICATION_DIRECTORY
        )
    if legacy_application.exists() and not legacy_application.is_dir():
        raise SystemExit(
            "legacy Data/Application path is not a directory: "
            + LEGACY_APPLICATION_DIRECTORY
        )

    migration_state = (
        "private/var/installd/Library/MobileInstallation/RoleUserMigration.plist",
        "private/var/installd/Library/Preferences/"
        "com.apple.mobile.installation.plist",
        "private/var/mobile/Library/Preferences/com.apple.migration.plist",
        "private/var/mobile/Library/Preferences/com.apple.DataMigration.plist",
        "private/var/root/Library/MobileContainerManager/mcm_migration_status.plist",
    )
    remaining_migration_state = [
        relative for relative in migration_state if (root / relative).exists()
    ]
    if remaining_migration_state:
        raise SystemExit(
            "migration completion state remains: "
            + ", ".join(remaining_migration_state)
        )

    system_version = plistlib.loads(
        (root / "System/Library/CoreServices/SystemVersion.plist").read_bytes()
    )
    build = system_version.get("ProductBuildVersion")
    if not isinstance(build, str) or not build:
        raise SystemExit("SystemVersion.plist has no ProductBuildVersion")
    last_build_report = {}
    for relative in LAST_BUILD_FILES:
        path = root / relative
        if not path.is_file():
            raise SystemExit("missing MIIsBuildUpgrade state: " + relative)
        value = plistlib.loads(path.read_bytes())
        if value.get("ProductBuildVersion") != build:
            raise SystemExit(
                f"{relative} build {value.get('ProductBuildVersion')!r} "
                f"does not match {build!r}"
            )
        last_build_report[relative] = value.get("ProductBuildVersion")

    if args.fresh_start:
        sentinel = root / MIGRATION_SENTINEL
        sentinel_directory = root / MIGRATION_SENTINEL_DIRECTORY
        if not sentinel_directory.is_dir():
            raise SystemExit("missing migration sentinel directory")
        if not sentinel.is_file():
            raise SystemExit("missing DataMigration sentinel")
        sentinel_stat = sentinel.stat()
        sentinel_report = {
            "path": MIGRATION_SENTINEL,
            "uid": sentinel_stat.st_uid,
            "gid": sentinel_stat.st_gid,
            "mode": oct(sentinel_stat.st_mode & 0o7777),
        }
        if sentinel_stat.st_uid != 501 or sentinel_stat.st_gid != 501:
            raise SystemExit(f"invalid migration sentinel ownership: {sentinel_report}")

        launchservices = []
        for pattern in LAUNCHSERVICES_PATHS:
            launchservices.extend(root.glob(pattern))
        launchservices.extend(
            path
            for path in (root / "private/var/db/lsd").glob("*")
            if path.exists()
        )
        if launchservices:
            raise SystemExit(
                "fresh-start root still contains LaunchServices/lsd state: "
                + ", ".join(
                    path.relative_to(root).as_posix() for path in launchservices
                )
            )
    else:
        sentinel_report = {"path": MIGRATION_SENTINEL, "state": "not required"}

    print(
        json.dumps(
            {
                "status": "PASS",
                "staged_app_count": len(staged),
                "required_icon_count": len(expected),
                "icon_identifier_count": len(all_identifiers),
                "unique_icon_identifier_count": len(unique_identifiers),
                "application_directories": directory_report,
                "legacy_application_directory": (
                    "absent"
                    if not legacy_application.exists()
                    else "present-empty"
                ),
                "migration_completion_state": "removed",
                "current_build": build,
                "last_build_info": last_build_report,
                "migration_sentinel": sentinel_report,
                "launchservices_state": (
                    "removed for boot-time rebuild"
                    if args.fresh_start
                    else "preserved"
                ),
            },
            indent=2,
            sort_keys=True,
        )
    )


if __name__ == "__main__":
    main()
