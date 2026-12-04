#!/usr/bin/env bash
# Switch the tracked NX741J board, defconfig and XNU series between the two
# independent boot routes. The active files stay dirty after a switch; build
# the selected profile, then switch back before committing unrelated work.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
PROFILE_ROOT=$REPO/configs/routes
ACTIVE_BOARD=$REPO/board.toml
ACTIVE_CONFIG=$REPO/configs/nx741j_defconfig
ACTIVE_SERIES=$REPO/patches/xnu/series
FORCE=0
DRY_RUN=0

usage() {
	cat >&2 <<'EOF'
usage: scripts/switch-route.sh <status|route-a|route-b> [--force] [--dry-run]

route-a: ABL -> boot_a -> SWEETXNU -> XNU -> HFSX ufsroot0 (default, active)
route-b: efisp -> Mu UEFI -> DarwinBoot -> NativeUfs/APFS (paused by owner)

Without --force, the script refuses to overwrite active files that match neither
profile. Switching changes tracked files on purpose; do not commit those active
changes unless the route choice itself is intended.
EOF
}

profile_matches() {
	local route=$1
	local root=$PROFILE_ROOT/$route
	cmp -s "$root/board.toml" "$ACTIVE_BOARD" &&
		cmp -s "$root/nx741j_defconfig" "$ACTIVE_CONFIG" &&
		cmp -s "$root/xnu-series" "$ACTIVE_SERIES"
}

active_name() {
	if profile_matches route-a; then
		printf 'route-a'
	elif profile_matches route-b; then
		printf 'route-b'
	else
		printf 'custom'
	fi
}

copy_atomic() {
	local source=$1
	local destination=$2
	local temporary="${destination}.route-switch.$$"
	cp -f "$source" "$temporary"
	mv -f "$temporary" "$destination"
}

switch_to() {
	local route=$1
	local root=$PROFILE_ROOT/$route
	local current

	[[ -f $root/board.toml && -f $root/nx741j_defconfig && -f $root/xnu-series ]] || {
		echo "incomplete route profile: $root" >&2
		exit 1
	}
	current=$(active_name)
	if [[ $current == custom && $FORCE -ne 1 ]]; then
		echo "active board/config/series match no profile; rerun with --force" >&2
		echo "current files: $ACTIVE_BOARD $ACTIVE_CONFIG $ACTIVE_SERIES" >&2
		exit 1
	fi

	echo "active=$current target=$route"
	if [[ $DRY_RUN -eq 1 ]]; then
		echo "dry run: no files changed"
		return
	fi

	copy_atomic "$root/board.toml" "$ACTIVE_BOARD"
	copy_atomic "$root/nx741j_defconfig" "$ACTIVE_CONFIG"
	copy_atomic "$root/xnu-series" "$ACTIVE_SERIES"

	profile_matches "$route" || {
		echo "route switch verification failed: $route" >&2
		exit 1
	}
	echo "active route: $route"
	if [[ $route == route-b ]]; then
		echo "WARNING: route B is paused by the owner." >&2
		echo "Do not mix it with boot_a and do not flash boot_a for this profile." >&2
	fi
	if git -C "$REPO" diff --quiet -- \
		board.toml configs/nx741j_defconfig patches/xnu/series; then
		echo "active files match git HEAD"
	else
		echo "active files differ from git HEAD; switch back to route-a before unrelated commits"
	fi
}

command=${1:-status}
shift || true
for argument in "$@"; do
	case $argument in
	--force) FORCE=1 ;;
	--dry-run) DRY_RUN=1 ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown argument: $argument" >&2; usage; exit 2 ;;
	esac
done

case $command in
status)
	echo "active=$(active_name)"
	echo "board=$ACTIVE_BOARD"
	echo "config=$ACTIVE_CONFIG"
	echo "series=$ACTIVE_SERIES"
	;;
route-a|route-b)
	switch_to "$command"
	;;
-h|--help)
	usage
	;;
*)
	usage
	exit 2
	;;
esac
