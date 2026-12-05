#!/usr/bin/env python3
"""Prepare an iOS root to retry built-in staged-app installation.

The 20H392 root seed lacks the two Application container directories and
already contains a RoleUserMigration marker. As a result, first boot records
"System App Migration is complete" while all 32 apps remain under
private/var/staged_system_apps.

The default is read-only. With --apply this script:
  * creates the missing Application directories with mobile ownership;
  * removes only MobileInstallation/RoleUserMigration.plist so installd
    re-evaluates the staged system apps on the next boot.

It does not alter app bundles, LaunchServices stores, containers.sqlite3,
boot images, or any partition metadata.
"""

import argparse
import json
import os
import pathlib


APPLICATION_DIRECTORIES = (
    ("private/var/containers/Bundle/Application", 501, 501),
    ("private/var/containers/Data/Application", 501, 501),
)
MIGRATION_MARKER = (
    "private/var/installd/Library/MobileInstallation/RoleUserMigration.plist"
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    root = args.root.resolve()
    if not root.is_dir():
        parser.error(f"missing mounted root: {root}")

    actions = []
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

    marker = root / MIGRATION_MARKER
    if marker.exists():
        actions.append({"action": "remove-marker", "path": MIGRATION_MARKER})
        if args.apply:
            marker.unlink()
    else:
        actions.append({"action": "marker-absent", "path": MIGRATION_MARKER})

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
                "staged_system_app_count": staged_count,
                "actions": actions,
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
