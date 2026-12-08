#!/usr/bin/env bash
# Read-only audit of an iOS HFSX root before or after first boot.
#
# This distinguishes a real first-boot system-app migration from an icon-only
# workaround. It does not write the image or any partition on a device.
set -euo pipefail

[[ $# -eq 1 ]] || {
	echo "usage: $0 IOSROOT_HFSX_IMAGE" >&2
	exit 2
}
image=$1
[[ -f $image ]] || { echo "missing image: $image" >&2; exit 1; }

module=/opt/work/wslk-6.18.58.1/fs/hfsplus/hfsplus.ko
mountpoint=/opt/work/iosroot-inspect
if ! grep -qw hfsplus /proc/filesystems; then
	[[ -f $module ]] || { echo "hfsplus is unavailable" >&2; exit 1; }
	insmod -f "$module"
fi

mkdir -p "$mountpoint"
if mountpoint -q "$mountpoint"; then
	echo "refusing to reuse mounted $mountpoint" >&2
	exit 1
fi

loop=$(losetup -r -f --show "$image")
cleanup() {
	if mountpoint -q "$mountpoint"; then
		umount "$mountpoint"
	fi
	losetup -d "$loop" 2>/dev/null || true
}
trap cleanup EXIT
mount -t hfsplus -o ro "$loop" "$mountpoint"

echo "== image"
stat -c 'size=%s mtime=%y path=%n' "$image"
echo

echo "== application state"
for relative in \
	Applications \
	private/var/staged_system_apps \
	private/var/containers/Bundle/Application \
	private/var/containers/Data/Application \
	private/var/mobile/Containers/Data/Application; do
	path=$mountpoint/$relative
	printf '%-62s ' "$relative"
	if [[ ! -e $path ]]; then
		echo MISSING
		continue
	fi
	stat -c 'uid=%u gid=%g mode=%a mtime=%y' "$path"
	printf '  entries='
	find "$path" -mindepth 1 -maxdepth 1 -type d | wc -l
done
echo

echo "== DataMigration force sentinel"
for relative in \
	private/var/datamigrator \
	private/var/datamigrator/migrate; do
	path=$mountpoint/$relative
	printf '%-62s ' "$relative"
	if [[ ! -e $path ]]; then
		echo MISSING
		continue
	fi
	stat -c 'uid=%u gid=%g mode=%a size=%s mtime=%y' "$path"
done
echo

echo "== migration and LaunchServices state"
{
	find "$mountpoint/private/var" \
		\( -iname 'com.apple.DataMigration.plist' \
		   -o -iname 'com.apple.migration.plist' \
		   -o -iname 'com.apple.migrationpluginwrapper.plist' \
		   -o -iname 'LastBuildInfo.plist' \
		   -o -iname 'MigrationInfo.plist' \
		   -o -iname 'RoleUserMigration.plist' \
		   -o -iname 'SystemAppInstallState.plist' \
		   -o -iname 'BackupSystemAppInstallState.plist' \
		   -o -iname 'mcm_migration_status.plist' \
		   -o -iname '*LaunchServices*' \
		   -o -iname '*lsdidentifiers*' \
		   -o -iname 'com.apple.lsd.*' \
		   -o -iname '*IconState*' \
		   -o -iname '*com.apple.LaunchServices*' \
		   -o -iname '*IconServices*' \
		   -o -iname '*iconscache*' \
		   -o -iname 'container*' \) \
		-printf '%y %s %u:%g %TY-%Tm-%Td %TH:%TM:%TS %p\n' 2>/dev/null
} | sort
echo

echo "== migration implementation"
find "$mountpoint" -xdev -type f \
	\( -iname '*datamigrat*' \
	   -o -iname '*migrationpluginwrapper*' \
	   -o -iname '*SystemAppMigrator*' \
	   -o -path '*DataMigration*.framework*' \) \
	-printf '%s %u:%g %p\n' 2>/dev/null | sort -n
echo

echo "== migration-related plist values"
python3 - "$mountpoint" <<'PY'
import json
import pathlib
import plistlib
import sys

root = pathlib.Path(sys.argv[1])
needles = (
    "com.apple.datamigration",
    "com.apple.migration",
    "lastbuildinfo",
    "migrationinfo",
    "roleusermigration",
    "mcm_migration_status",
)
for path in sorted((root / "private/var").rglob("*.plist")):
    lowered = path.name.lower()
    if not any(needle in lowered for needle in needles):
        continue
    relative = path.relative_to(root)
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        print(f"{relative}: parse_error={error}")
        continue
    print(f"{relative}: {json.dumps(value, sort_keys=True, default=repr)}")
PY
echo

echo "== launchd migration events"
launchd_log=$mountpoint/private/var/log/com.apple.xpc.launchd/launchd.log
if [[ -f $launchd_log ]]; then
	strings -a "$launchd_log" |
		grep -E \
			'datamigrator|migrationpluginwrapper|SystemAppMigrator|MobileInstallation|com.apple.lsd|LaunchServices|SpringBoard' |
		tail -500 || true
else
	echo "launchd.log=MISSING"
fi
echo

echo "== MobileInstallation log tail"
find "$mountpoint/private/var" -type f \
	\( -name 'mobile_installation.log*' \
	   -o -name '*installd*.log*' \
	   -o -name '*datamigrator*.log*' \
	   -o -name '*lsd*.log*' \) \
	-size -32M -print0 2>/dev/null |
	while IFS= read -r -d '' path; do
		echo "----- ${path#"$mountpoint"}"
		strings -a "$path" | tail -300
	done
