#!/usr/bin/env python3
"""Find and optionally repair built-in applications missing from IconState.

Run against a mounted postboot iOS root. The default is read-only. With
--apply, only private/var/mobile/Library/SpringBoard/IconState.plist is
rewritten, preserving its owner and mode.
"""

import argparse
import json
import os
import pathlib
import plistlib
import sys


EXTRA_APPLICATIONS = ("Applications/Camera.app",)
PAGE_SIZE = 24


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
    info = path / "Info.plist"
    if not info.is_file():
        return None
    try:
        data = plistlib.loads(info.read_bytes())
    except Exception:
        return None
    result = data.get("CFBundleIdentifier")
    return result if isinstance(result, str) else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=pathlib.Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    root = args.root.resolve()
    state_path = root / "private/var/mobile/Library/SpringBoard/IconState.plist"
    if not state_path.is_file():
        parser.error(f"missing {state_path}")

    candidates = {}
    staged = root / "private/var/staged_system_apps"
    if staged.is_dir():
        for path in sorted(staged.glob("*.app")):
            identifier = bundle_id(path)
            if identifier:
                candidates[identifier] = path.relative_to(root).as_posix()
    for relative in EXTRA_APPLICATIONS:
        path = root / relative
        if path.is_dir():
            identifier = bundle_id(path)
            if identifier:
                candidates[identifier] = relative

    state = plistlib.loads(state_path.read_bytes())
    present = set(identifiers(state))
    missing = {
        identifier: path
        for identifier, path in sorted(candidates.items())
        if identifier not in present
    }

    csstores = list(
        root.glob(
            "private/var/mobile/Containers/Data/InternalDaemon/*/"
            "Library/Caches/SystemDataOnly-com.apple.LaunchServices-*.csstore"
        )
    )
    csstore_data = b"".join(path.read_bytes() for path in csstores)
    registration = {
        identifier: (
            identifier.encode() in csstore_data
            or identifier.encode("utf-16-le") in csstore_data
        )
        for identifier in candidates
    }

    report = {
        "icon_state": str(state_path),
        "icon_state_mode": oct(state_path.stat().st_mode & 0o7777),
        "icon_state_uid": state_path.stat().st_uid,
        "icon_state_gid": state_path.stat().st_gid,
        "candidate_count": len(candidates),
        "present_count": len(candidates) - len(missing),
        "missing": missing,
        "launchservices_registration": registration,
    }
    print(json.dumps(report, indent=2, sort_keys=True))
    unregistered = [name for name, found in registration.items() if not found]
    if unregistered:
        print(
            "WARNING: bundle IDs not found verbatim in SystemDataOnly csstore: "
            + ", ".join(unregistered),
            file=sys.stderr,
        )
    if not args.apply or not missing:
        return

    page = []
    for identifier in missing:
        page.append(identifier)
        if len(page) == PAGE_SIZE:
            state.setdefault("iconLists", []).append(page)
            page = []
    if page:
        state.setdefault("iconLists", []).append(page)

    mode = state_path.stat().st_mode
    uid = state_path.stat().st_uid
    gid = state_path.stat().st_gid
    data = plistlib.dumps(state, fmt=plistlib.FMT_BINARY, sort_keys=False)
    temporary = state_path.with_name(state_path.name + ".repair")
    temporary.write_bytes(data)
    os.chown(temporary, uid, gid)
    os.chmod(temporary, mode & 0o7777)
    os.replace(temporary, state_path)
    print(f"APPLIED: added {len(missing)} applications to {state_path}")


if __name__ == "__main__":
    main()
