#!/usr/bin/env bash
# Run a command against a HFSX iOS root image without leaking CRLF from a
# Windows shell into mount paths or command arguments.
#
# Usage:
#   with-postboot-root.sh IMAGE COMMAND [ARG...]
#   with-postboot-root.sh --rw IMAGE COMMAND [ARG...]
#
# The mount is available at /opt/work/iosroot-inspect through POSTBOOT_ROOT.
# Read-only is the default. Use --rw only with a disposable working copy.
set -euo pipefail

mode=ro
if [[ ${1:-} == --rw ]]; then
	mode=rw
	shift
fi

[[ $# -ge 2 ]] || {
	echo "usage: $0 [--rw] IMAGE COMMAND [ARG...]" >&2
	exit 2
}
image=$1
shift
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

loop=
if [[ $mode == ro ]]; then
	loop=$(losetup -r -f --show "$image")
fi
cleanup() {
	if mountpoint -q "$mountpoint"; then
		umount "$mountpoint"
	fi
	if [[ -n ${loop:-} ]]; then
		losetup -d "$loop" 2>/dev/null || true
	fi
}
trap cleanup EXIT

if [[ $mode == rw ]]; then
	# Match the data-a-live build path: the hfsplus driver needs the loop and
	# force options in the same mount request, or it silently downgrades a
	# journaled volume to read-only.
	mount -t hfsplus -o loop,force "$image" "$mountpoint"
else
	mount -t hfsplus -o ro "$loop" "$mountpoint"
fi
POSTBOOT_ROOT=$mountpoint "$@"
