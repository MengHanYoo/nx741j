#!/usr/bin/env bash
# Read-only inventory of the app registration and SpringBoard state in a
# postboot HFSX snapshot. This script never writes to the image or a device.
set -euo pipefail

[[ $# -eq 1 ]] || {
	echo "usage: $0 POSTBOOT_HFSX_IMAGE" >&2
	exit 2
}
image=$1
[[ -f $image ]] || { echo "missing image: $image" >&2; exit 1; }

module=/opt/work/wslk-6.18.58.1/fs/hfsplus/hfsplus.ko
mountpoint=/opt/work/iosroot-inspect
if grep -qw hfsplus /proc/filesystems; then
	:
elif [[ -f $module ]]; then
	insmod -f "$module"
else
	echo "hfsplus is unavailable" >&2
	exit 1
fi

mkdir -p "$mountpoint"
if mountpoint -q "$mountpoint"; then
	echo "refusing to reuse mounted $mountpoint" >&2
	exit 1
fi
loop=$(losetup -r -f --show "$image")
mount -t hfsplus -o ro "$loop" "$mountpoint"
cleanup() {
	if mountpoint -q "$mountpoint"; then
		umount "$mountpoint"
	fi
	if [[ -n ${loop:-} ]]; then
		losetup -d "$loop" 2>/dev/null || true
	fi
}
trap cleanup EXIT

echo "== applications"
find "$mountpoint/Applications" -maxdepth 1 -mindepth 1 -type d \
	-printf '%f\n' | sort
printf 'application_bundle_count='
find "$mountpoint/Applications" -maxdepth 1 -mindepth 1 -type d | wc -l

echo "== staged system applications"
if [[ -d $mountpoint/private/var/staged_system_apps ]]; then
	find "$mountpoint/private/var/staged_system_apps" \
		-maxdepth 1 -mindepth 1 -type d -printf '%f\n' | sort
	printf 'staged_system_app_count='
	find "$mountpoint/private/var/staged_system_apps" \
		-maxdepth 1 -mindepth 1 -type d | wc -l
else
	echo "staged_system_apps=MISSING"
fi

echo "== MobileInstallation and LaunchServices files"
find "$mountpoint/private/var" \
	\( -iname 'MobileInstallation' -o -iname '*LaunchServices*' \
	   -o -iname '*IconState*' -o -iname '*iconservices*' \) \
	-printf '%y %s %p\n' 2>/dev/null | sort | head -400

echo "== MobileInstallation trees"
for directory in \
	"$mountpoint/private/var/installd/Library/MobileInstallation" \
	"$mountpoint/private/var/mobile/Containers/Data/InternalDaemon/F96268A0-DA2A-4CF0-888D-139B5DE9FC7C/Library/MobileInstallation"; do
	echo "-- $directory"
	find "$directory" -maxdepth 4 -printf '%y %s %p\n' 2>/dev/null | sort | head -200
done

echo "== container counts"
for directory in \
	"$mountpoint/private/var/containers/Bundle/Application" \
	"$mountpoint/private/var/containers/Data/Application" \
	"$mountpoint/private/var/mobile/Containers/Data/Application"; do
	printf '%s=' "$directory"
	if [[ -d $directory ]]; then
		find "$directory" -mindepth 1 -maxdepth 1 -type d | wc -l
	else
		echo 0
	fi
done

echo "== SpringBoard state"
find "$mountpoint/private/var/mobile/Library/SpringBoard" \
	-maxdepth 2 -printf '%y %s %p\n' 2>/dev/null | sort | head -250

echo "== relevant logs"
find "$mountpoint/private/var" -type f \
	\( -iname '*launchd*' -o -iname '*lsd*' -o -iname '*SpringBoard*' \
	   -o -iname '*installd*' -o -iname '*MobileInstallation*' \) \
	-printf '%s %p\n' 2>/dev/null | sort -n | tail -250

echo "== plist summaries"
python3 - "$mountpoint" <<'PY'
import json
import pathlib
import plistlib
import sys

root = pathlib.Path(sys.argv[1])
paths = [
    root / "private/var/mobile/Library/MobileInstallation/LastLaunchServicesMap.plist",
    root / "private/var/mobile/Library/SpringBoard/IconState.plist",
]
for path in root.glob("private/var/mobile/Library/Caches/com.apple.LaunchServices*"):
    paths.append(path)
for path in paths:
    if not path.exists():
        print(f"{path.relative_to(root)}: MISSING")
        continue
    print(f"{path.relative_to(root)}: {path.stat().st_size} bytes")
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        print(f"  parse_error={error}")
        continue
    if isinstance(value, dict):
        print("  keys=" + json.dumps(sorted(value.keys())[:100]))
        bundle_ids = value.get("ApplicationBundles") or value.get("Applications")
        if isinstance(bundle_ids, dict):
            print("  applications=" + json.dumps(sorted(bundle_ids.keys())))
    elif isinstance(value, list):
        print(f"  list_count={len(value)}")

for relative in (
    "private/var/mobile/Library/SpringBoard/IconState.plist",
    "private/var/mobile/Library/Preferences/com.apple.SpringBoard.plist",
    "private/var/mobile/Library/Preferences/com.apple.springboard.plist",
):
    path = root / relative
    if not path.exists():
        continue
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        print(f"{relative}: FULL_PARSE_ERROR={error}")
        continue
    print(f"{relative}: full_json={json.dumps(value, sort_keys=True)}")
PY

echo "== launchd service events"
launchd_log=$mountpoint/private/var/log/com.apple.xpc.launchd/launchd.log
if [[ -f $launchd_log ]]; then
	grep -E \
		'SpringBoard|com.apple.lsd|com.apple.installd|MobileInstallation|LaunchServices|IconState|crash|Crash|failed|Failed' \
		"$launchd_log" | tail -500 || true
else
	echo "launchd.log=MISSING"
fi

echo "== lsd and installd logs"
find "$mountpoint/private/var" -type f \
	\( -path '*com.apple.lsd*' -o -path '*MobileInstallation*' \
	   -o -path '*installd*' \) -size -32M \
	-print0 2>/dev/null |
	while IFS= read -r -d '' path; do
		printf '%s\n' "----- $path"
		strings -a "$path" | tail -250
	done
