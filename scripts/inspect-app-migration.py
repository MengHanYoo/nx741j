#!/usr/bin/env python3
"""Inspect staged-system-app migration and container state on an iOS root.

This is read-only. Run it against the directory exported by
with-postboot-root.sh after mounting a postboot HFSX snapshot.
"""

import argparse
import json
import pathlib
import plistlib
import shutil
import sqlite3
import tempfile


def load_plist(path):
    try:
        return plistlib.loads(path.read_bytes())
    except Exception:
        return None


def bundle_id(app):
    info = load_plist(app / "Info.plist")
    if isinstance(info, dict) and isinstance(info.get("CFBundleIdentifier"), str):
        return info["CFBundleIdentifier"]
    return None


def container_identifier(directory):
    metadata = directory / ".com.apple.mobile_container_manager.metadata.plist"
    value = load_plist(metadata)
    if not isinstance(value, dict):
        return None
    for key in (
        "MCMMetadataIdentifier",
        "MCMMetadataInfoIdentifier",
        "Identifier",
    ):
        if isinstance(value.get(key), str):
            return value[key]
    return None


def container_map(directory):
    result = {}
    if not directory.is_dir():
        return result
    for child in directory.iterdir():
        if not child.is_dir():
            continue
        identifier = container_identifier(child)
        if identifier:
            result.setdefault(identifier, []).append(child.name)
    return result


def sqlite_matches(path, identifiers):
    if not path.is_file():
        return {"present": False}
    with tempfile.TemporaryDirectory(prefix="ios-containers-db-") as temporary:
        copied = pathlib.Path(temporary) / "containers.sqlite3"
        shutil.copy2(path, copied)
        for suffix in ("-wal", "-shm"):
            sidecar = pathlib.Path(str(path) + suffix)
            if sidecar.is_file():
                shutil.copy2(sidecar, pathlib.Path(str(copied) + suffix))
        connection = sqlite3.connect(copied)
        try:
            tables = [
                row[0]
                for row in connection.execute(
                    "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"
                )
            ]
            matches = {}
            for table in tables:
                column_info = list(
                    connection.execute(f'PRAGMA table_info("{table}")')
                )
                columns = [
                    row[1]
                    for row in column_info
                    if str(row[2]).upper() != "BLOB" and row[1] != "data"
                ]
                if not columns:
                    continue
                quoted = ", ".join(f'"{column}"' for column in columns)
                rows = connection.execute(
                    f'SELECT {quoted} FROM "{table}"'
                ).fetchall()
                for row in rows:
                    text = " ".join(str(value) for value in row)
                    for identifier in identifiers:
                        if identifier in text:
                            matches.setdefault(identifier, []).append(
                                {
                                    "table": table,
                                    "columns": columns,
                                    "row": list(row),
                                }
                            )
            return {"present": True, "tables": tables, "matches": matches}
        finally:
            connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    args = parser.parse_args()
    root = args.root.resolve()

    staged = {}
    staged_dir = root / "private/var/staged_system_apps"
    if staged_dir.is_dir():
        for app in sorted(staged_dir.glob("*.app")):
            identifier = bundle_id(app)
            if identifier:
                staged[identifier] = app.name

    placeholders = {}
    placeholder_dir = root / "System/Library/AppPlaceholders"
    if placeholder_dir.is_dir():
        for app in sorted(placeholder_dir.glob("*.app")):
            identifier = bundle_id(app)
            if identifier:
                placeholders[identifier] = app.name

    bundle_containers = container_map(
        root / "private/var/containers/Bundle/Application"
    )
    data_containers = container_map(
        root / "private/var/mobile/Containers/Data/Application"
    )
    containers_db = root / "private/var/root/Library/MobileContainerManager/containers.sqlite3"
    migration_files = {
        relative: (root / relative).is_file()
        for relative in (
            "private/var/installd/Library/MobileInstallation/LastBuildInfo.plist",
            "private/var/installd/Library/MobileInstallation/MigrationInfo.plist",
            "private/var/installd/Library/MobileInstallation/RoleUserMigration.plist",
            "private/var/root/Library/MobileContainerManager/mcm_migration_status.plist",
        )
    }

    apps = {}
    for identifier, app_name in staged.items():
        apps[identifier] = {
            "staged_app": app_name,
            "placeholder_app": placeholders.get(identifier),
            "bundle_containers": bundle_containers.get(identifier, []),
            "data_containers": data_containers.get(identifier, []),
        }

    report = {
        "staged_count": len(staged),
        "placeholder_count": len(placeholders),
        "bundle_container_count": sum(len(value) for value in bundle_containers.values()),
        "data_container_count": sum(len(value) for value in data_containers.values()),
        "migration_files": migration_files,
        "apps": apps,
        "container_database": sqlite_matches(containers_db, set(staged)),
    }
    print(json.dumps(report, indent=2, sort_keys=True, default=repr))


if __name__ == "__main__":
    main()
