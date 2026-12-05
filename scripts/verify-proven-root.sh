#!/usr/bin/env bash
# Reject a structurally complete HFSX image whose launchd payload is zero or
# otherwise not the pinned 20H392 executable.
set -euo pipefail

EXPECTED_LAUNCHD=12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c

usage() {
	echo "usage: $0 ROOT_IMAGE" >&2
	exit 2
}

[[ $# -eq 1 ]] || usage
image=$1
[[ -f $image ]] || { echo "missing root image: $image" >&2; exit 1; }
command -v fls >/dev/null || { echo "missing fls from sleuthkit" >&2; exit 1; }
command -v icat >/dev/null || { echo "missing icat from sleuthkit" >&2; exit 1; }

entries=$(fls -f hfs -r -p "$image" | awk '
	$NF == "sbin/launchd" { print $2 }
')
[[ $(wc -w <<<"$entries") -eq 1 ]] ||
	{ echo "expected exactly one sbin/launchd entry, got: $entries" >&2; exit 1; }
inode=${entries%:}

actual=$(icat -f hfs "$image" "$inode" | sha256sum | awk '{ print $1 }')
if [[ $actual != "$EXPECTED_LAUNCHD" ]]; then
	echo "FAIL: sbin/launchd sha256 $actual != $EXPECTED_LAUNCHD" >&2
	echo "refusing a root whose process 1 would return ENOEXEC" >&2
	exit 1
fi

echo "PASS: sbin/launchd inode=$inode sha256=$actual"
