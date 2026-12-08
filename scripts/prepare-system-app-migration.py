#!/usr/bin/env python3
"""Prepare a pristine iOS root for a real first-boot migration.

The 20H392 root seed contains com.apple.migration.plist with the current
build, stale MobileInstallation/MCM completion state, and pre-seeded
LaunchServices data. On a non-APFS bring-up root that state can make
MobileInstallation report "System App Migration is complete" while all 32
apps remain under private/var/staged_system_apps.

The script is read-only unless --apply is used. A successful preparation:
  * keeps the real App Data root at
    private/var/mobile/Containers/Data/Application;
  * creates the real Bundle and Data application roots when absent;
  * removes stale migration completion state;
  * writes DataMigration's explicit one-shot sentinel at
    private/var/datamigrator/migrate;
  * preserves or seeds LastBuildInfo.plist and MigrationInfo.plist for the
    current build so MIIsBuildUpgrade does not classify a missing file as an
    erase install before consulting DataMigration;
  * optionally removes LaunchServices/lsd caches and SpringBoard state so
    lsd and SpringBoard rebuild them from the migrated installation state.

It does not alter app bundles, containers.sqlite3, boot images, or partition
metadata. The sentinel is intentionally consumed by datamigrator on the next
boot; it must not be treated as a permanent marker.
"""

import argparse
import json
import os
import pathlib
import plistlib
import shutil


APPLICATION_DIRECTORIES = (
    ("private/var/containers/Bundle/Application", 501, 501),
    ("private/var/mobile/Containers/Data/Application", 501, 501),
)
MIGRATION_SENTINEL_DIRECTORY = ("private/var/datamigrator", 501, 501)
MIGRATION_SENTINEL = "private/var/datamigrator/migrate"
LAST_BUILD_FILES = (
    "private/var/installd/Library/MobileInstallation/LastBuildInfo.plist",
    "private/var/installd/Library/MobileInstallation/MigrationInfo.plist",
)
MIGRATION_STATE_FILES = (
    "private/var/installd/Library/MobileInstallation/RoleUserMigration.plist",
    "private/var/installd/Library/Preferences/com.apple.mobile.installation.plist",
    "private/var/mobile/Library/Preferences/com.apple.migration.plist",
    "private/var/mobile/Library/Preferences/com.apple.DataMigration.plist",
    "private/var/mobile/Library/Preferences/com.apple.migrationpluginwrapper.plist",
    "private/var/root/Library/MobileContainerManager/mcm_migration_status.plist",
)
LAUNCHSERVICES_PATTERNS = (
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
LAUNCHSERVICES_TREES = (
    "private/var/containers/Shared/SystemGroup/"
    "systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache",
    "private/var/mobile/Documents/com.apple.springboard.appLibrary",
    "private/var/db/lsd",
)
SPRINGBOARD_STATE_FILES = (
    "private/var/mobile/Library/SpringBoard/IconState.plist",
    "private/var/mobile/Library/SpringBoard/TodayViewArchive.plist",
    "private/var/mobile/Library/SpringBoard/RecentAppLayouts.pb.lzfse",
)
LEGACY_APPLICATION_DIRECTORIES = (
    "private/var/containers/Data/Application",
)


def inside_root(root, path):
    try:
        path.resolve().relative_to(root)
        return path != root
    except ValueError:
        return False


def current_build_version(root):
    path = root / "System/Library/CoreServices/SystemVersion.plist"
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        raise SystemExit(f"cannot read {path.relative_to(root)}: {error}")
    build = value.get("ProductBuildVersion")
    if not isinstance(build, str) or not build:
        raise SystemExit("SystemVersion.plist has no ProductBuildVersion")
    return build


def validate_last_build_info(root, build):
    result = {}
    for relative in LAST_BUILD_FILES:
        path = root / relative
        if not path.is_file():
            raise SystemExit(
                "MIIsBuildUpgrade would treat a missing file as an erase install: "
                + relative
            )
        try:
            value = plistlib.loads(path.read_bytes())
        except Exception as error:
            raise SystemExit(f"cannot parse {relative}: {error}")
        recorded = value.get("ProductBuildVersion")
        if recorded != build:
            raise SystemExit(
                f"{relative} records build {recorded!r}, expected {build!r}"
            )
        result[relative] = {
            "ProductBuildVersion": recorded,
            "FullVersionString": value.get("FullVersionString"),
        }
    return result


def load_build_state_source(source, build):
    if source is None:
        return {}
    source = source.resolve()
    if not source.is_dir():
        raise SystemExit(f"missing build-state source directory: {source}")
    result = {}
    for relative in LAST_BUILD_FILES:
        name = pathlib.Path(relative).name
        path = source / name
        if not path.is_file():
            raise SystemExit(f"missing build-state source file: {path}")
        try:
            value = plistlib.loads(path.read_bytes())
        except Exception as error:
            raise SystemExit(f"cannot parse build-state source {path}: {error}")
        if value.get("ProductBuildVersion") != build:
            raise SystemExit(
                f"{path} records build {value.get('ProductBuildVersion')!r}, "
                f"expected {build!r}"
            )
        result[name] = path
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument(
        "--reset-launchservices",
        action="store_true",
        help="remove LaunchServices stores, icon caches, and SpringBoard icon state",
    )
    parser.add_argument(
        "--build-state-source",
        type=pathlib.Path,
        help=(
            "directory containing the matching LastBuildInfo.plist and "
            "MigrationInfo.plist to seed when absent"
        ),
    )
    args = parser.parse_args()
    root = args.root.resolve()
    if not root.is_dir():
        parser.error(f"missing mounted root: {root}")

    build = current_build_version(root)
    actions = []
    seeded_build_state = load_build_state_source(args.build_state_source, build)
    for relative in LAST_BUILD_FILES:
        path = root / relative
        if path.is_file():
            continue
        name = pathlib.Path(relative).name
        if name not in seeded_build_state:
            continue
        actions.append(
            {
                "action": "seed-last-build-info",
                "path": relative,
                "source": str(seeded_build_state[name]),
                "uid": 33,
                "gid": 33,
                "mode": "0644",
            }
        )
        if args.apply:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(seeded_build_state[name].read_bytes())
            os.chown(path, 33, 33)
            path.chmod(0o644)

    if args.apply or all((root / relative).is_file() for relative in LAST_BUILD_FILES):
        last_build_info = validate_last_build_info(root, build)
    else:
        last_build_info = {
            relative: {"state": "missing; seed with --apply --build-state-source"}
            for relative in LAST_BUILD_FILES
        }
    for relative, uid, gid in APPLICATION_DIRECTORIES:
        path = root / relative
        if path.is_dir():
            actions.append({"action": "keep-directory", "path": relative})
            continue
        actions.append(
            {
                "action": "create-directory",
                "path": relative,
                "uid": uid,
                "gid": gid,
                "mode": "0755",
            }
        )
        if args.apply:
            path.mkdir(parents=True, exist_ok=True)
            os.chown(path, uid, gid)
            path.chmod(0o755)

    sentinel_directory, sentinel_uid, sentinel_gid = MIGRATION_SENTINEL_DIRECTORY
    sentinel_dir = root / sentinel_directory
    if sentinel_dir.is_dir():
        actions.append(
            {"action": "keep-migration-sentinel-directory", "path": sentinel_directory}
        )
    else:
        actions.append(
            {
                "action": "create-migration-sentinel-directory",
                "path": sentinel_directory,
                "uid": sentinel_uid,
                "gid": sentinel_gid,
                "mode": "0755",
            }
        )
        if args.apply:
            sentinel_dir.mkdir(parents=True, exist_ok=True)
            os.chown(sentinel_dir, sentinel_uid, sentinel_gid)
            sentinel_dir.chmod(0o755)

    sentinel = root / MIGRATION_SENTINEL
    actions.append(
        {
            "action": "create-migration-sentinel",
            "path": MIGRATION_SENTINEL,
            "uid": sentinel_uid,
            "gid": sentinel_gid,
            "mode": "0644",
        }
    )
    if args.apply:
        sentinel.write_bytes(b"migrate\n")
        os.chown(sentinel, sentinel_uid, sentinel_gid)
        sentinel.chmod(0o644)

    for relative in MIGRATION_STATE_FILES:
        path = root / relative
        if path.exists():
            actions.append({"action": "remove-migration-state", "path": relative})
            if args.apply:
                path.unlink()
        else:
            actions.append({"action": "migration-state-absent", "path": relative})

    for relative in LEGACY_APPLICATION_DIRECTORIES:
        path = root / relative
        if path.is_dir() and not any(path.iterdir()):
            actions.append({"action": "remove-empty-legacy-directory", "path": relative})
            if args.apply:
                path.rmdir()
        elif path.exists():
            actions.append({"action": "keep-nonempty-legacy-directory", "path": relative})

    if args.reset_launchservices:
        cache_files = set()
        for pattern in LAUNCHSERVICES_PATTERNS:
            for path in root.glob(pattern):
                if path.is_file() and inside_root(root, path):
                    cache_files.add(path)
        for path in sorted(cache_files):
            relative = path.relative_to(root).as_posix()
            actions.append({"action": "remove-launchservices-file", "path": relative})
            if args.apply:
                path.unlink()

        for relative in LAUNCHSERVICES_TREES:
            path = root / relative
            if path.is_dir() and inside_root(root, path):
                actions.append(
                    {"action": "remove-launchservices-tree", "path": relative}
                )
                if args.apply:
                    shutil.rmtree(path)

        for relative in SPRINGBOARD_STATE_FILES:
            path = root / relative
            if path.is_file() and inside_root(root, path):
                actions.append(
                    {"action": "remove-springboard-state", "path": relative}
                )
                if args.apply:
                    path.unlink()

    staged = root / "private/var/staged_system_apps"
    staged_count = (
        sum(1 for child in staged.glob("*.app") if child.is_dir())
        if staged.is_dir()
        else 0
    )
    print(
        json.dumps(
            {
                "applied": args.apply,
                "reset_launchservices": args.reset_launchservices,
                "migration_sentinel": MIGRATION_SENTINEL,
                "current_build": build,
                "last_build_info": last_build_info,
                "staged_system_app_count": staged_count,
                "actions": actions,
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
