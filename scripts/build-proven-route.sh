#!/usr/bin/env bash
# Reproduce the device-proven NX741J iOS 16 boot assets on the local WSL host.
#
# The base root must be the original-IPSW-built HFSX image documented in
# SWEET-ROOT-2026-11-22.md. iosroot-GOLDEN.img is never an input here.
#
# HFSX is modified on a local Linux filesystem, then published to ROOT after
# all checks pass. On WSL, the explicit "loop,rw" mount option can downgrade
# the loop device to read-only; "loop,force" mounts it read-write as expected.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
COLLECT=${COLLECT:-/mnt/e/default-workspace/z80u-collect}
OUT=${OUT:-$REPO/out/proven-route}
BUILD=${BUILD:-$OUT/build}
BASE_ROOT=${BASE_ROOT:-$COLLECT/iosroot-artifacts/iosroot-NX741J-20H392-20261122.img}
ROOT=${ROOT:-$COLLECT/iosroot-artifacts/iosroot-NX741J-20H392-proven-20261122.img}
ROOT_STAGE=${ROOT_STAGE:-/var/tmp/$(basename "$ROOT")}
EXTENTS=${EXTENTS:-$COLLECT/_tmp/nx741j-iosroot-extents-20261122.json}
IPSW_FIRMWARE=${IPSW_FIRMWARE:-/opt/work/ipsw/Firmware}
KERNEL=${KERNEL:-/opt/work/plk/k39-amfi.macho}
if [[ -z ${D22AP_ADT:-} ]]; then
	if [[ -f $COLLECT/repos/nx741j/tools/d22ap_raw.adt ]]; then
		D22AP_ADT=$COLLECT/repos/nx741j/tools/d22ap_raw.adt
	else
		D22AP_ADT=/opt/work/ipsw/d22ap.adt
	fi
fi
MOUNT=${MOUNT:-/opt/work/iosroot-proven-build}
USERDATA_FIRST=${USERDATA_FIRST:-4875048}
USERDATA_LAST=${USERDATA_LAST:-248838138}

TRUSTCACHE="$IPSW_FIRMWARE/087-86698-044.dmg.trustcache"
TRUSTCACHE+="+/opt/work/gpu/metal-out/plat/plugin.trst"
TRUSTCACHE+=" $IPSW_FIRMWARE/087-86593-047.dmg.trustcache"
TRUSTCACHE+="+$IPSW_FIRMWARE/087-86715-047.dmg.trustcache"

EXTRA="ufsrw=1 rootrw=1 unentitled_ios_sim_launch=1 ignition_level=1"
# XNU's interrupt-masked and preemption watchdogs stay enabled (wdt != -1); set
# WDT=-1 only for a boot where a known false positive is being triaged. A silent
# hang then panics into the captured console instead of looking like a dead boot.
WDT=${WDT:-1}
EXTRA+=" wdt_test=no_user_checkin launchd_unsecure_cache=1 wdt=$WDT"
EXTRA+=" sweetfb_hz=30 sweetfb_fill=1 pandora_scanout=0"
EXTRA+=" pandora_touch_gpio117=0 pandora_gpu=14 pandora_gpu_metal=1"
EXTRA+=" sweetsample=MobileGestaltHel,containermanage,cfprefsd,lsd,SpringBoard"

[[ $EUID -eq 0 ]] || { echo "run as root in WSL" >&2; exit 1; }

if [[ ! -f $BASE_ROOT ]]; then
	echo "== original-IPSW root is missing; rebuilding it from the pinned IPSW"
	IPSW_DIR=${IPSW_DIR:-/mnt/e/default-workspace/ipsw}
	ARTIFACT_DIR=$(dirname "$BASE_ROOT")
	env IPSW_DIR="$IPSW_DIR" ARTIFACT_DIR="$ARTIFACT_DIR" OUT="$BASE_ROOT" \
		bash "$REPO/scripts/build-iosroot-nx741j.sh"
fi

for file in "$BASE_ROOT" "$EXTENTS" "$KERNEL" "$D22AP_ADT" \
	"$REPO/proven-loader/build-payload.sh" \
	"$REPO/proven-loader/build-posix.sh"; do
	[[ -f $file ]] || { echo "missing input: $file" >&2; exit 1; }
done
mkdir -p "$OUT" "$BUILD"

if ! grep -qw hfsplus /proc/filesystems; then
	insmod -f /opt/work/wslk-6.18.58.1/fs/hfsplus/hfsplus.ko
fi

mkdir -p "$(dirname "$ROOT_STAGE")"
if [[ ! -f $ROOT_STAGE ]]; then
	echo "== copy original-IPSW root to local work disk"
	cp --sparse=always "$BASE_ROOT" "$ROOT_STAGE"
fi

check_known_hfs_state() {
	local output
	output=$(fsck.hfsplus -f -n "$ROOT_STAGE" 2>&1) && return 0
	if grep -q 'Volume header needs minor repair' <<<"$output" &&
	   grep -q '^(1, 0)$' <<<"$output"; then
		return 0
	fi
	printf '%s\n' "$output" >&2
	return 1
}

check_known_hfs_state
mkdir -p "$MOUNT"
if mountpoint -q "$MOUNT"; then umount "$MOUNT"; fi
cleanup_mount() {
	if mountpoint -q "$MOUNT"; then
		umount "$MOUNT" || true
	fi
}
trap cleanup_mount EXIT

mount -t hfsplus -o loop,ro,force "$ROOT_STAGE" "$MOUNT"
needs_patch=0
[[ -e $MOUNT/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache ]] ||
	needs_patch=1
[[ -e $MOUNT/System/Library/Extensions/NativeAdrenoMetal.bundle/NativeAdrenoMetal ]] ||
	needs_patch=1
[[ -e $MOUNT/private/var/fuxi/iosfw.img ]] || needs_patch=1
umount "$MOUNT"

if [[ $needs_patch == 1 ]]; then
	echo "== apply NX741J userland bring-up"
	mount -t hfsplus -o loop,force "$ROOT_STAGE" "$MOUNT"
	mount_opts=$(findmnt -rn -o OPTIONS --target "$MOUNT")
	if [[ ,$mount_opts, == *,ro,* ]]; then
		echo "HFSX was mounted read-only; ROOT_STAGE must live on a local Linux filesystem" >&2
		exit 1
	fi
	python3 "$REPO/scripts/apply-nx741j-root-bringup.py" "$MOUNT"
	python3 "$REPO/scripts/stage-proven-gpu.py" "$MOUNT"
	sync
	umount "$MOUNT"
	fsck.hfsplus -f -y "$ROOT_STAGE"
fi
check_known_hfs_state

echo "== verify process-1 executable"
bash "$REPO/scripts/verify-proven-root.sh" "$ROOT_STAGE"

echo "== resolve staged firmware extents"
FW_RANGES=$OUT/iosfw-ranges.json
FW_EXTENTS=$OUT/iosfw-extents.json
IOSFW_INODE_NUMBER=$(fls -f hfs -r -p "$ROOT_STAGE" |
	awk '/private\/var\/fuxi\/iosfw.img$/ && !found {print $2; found=1}' |
	tr -d ':')
[[ -n $IOSFW_INODE_NUMBER ]] || { echo "cannot find staged iosfw inode" >&2; exit 1; }
IOSFW_INODE="iosfw:$IOSFW_INODE_NUMBER"
python3 "$REPO/scripts/hfs-inode-ranges.py" \
	--snapshot "$ROOT_STAGE" --extents "$EXTENTS" \
	--userdata-first-lba "$USERDATA_FIRST" \
	--inode "$IOSFW_INODE" --out "$FW_RANGES"
python3 "$REPO/scripts/hfs-file-to-pinfw.py" \
	--ranges "$FW_RANGES" --out "$FW_EXTENTS"

echo "== build SWEETXNU payload"
env ROOT_EXTENTS="$EXTENTS" FW_EXTENTS="$FW_EXTENTS" \
	KERNEL="$KERNEL" TRUSTCACHE="$TRUSTCACHE" \
	D22AP_ADT="$D22AP_ADT" CPUS=8 RD=ufsroot0 DEBUG=0xc \
	bash "$REPO/proven-loader/build-payload.sh" "$BUILD" "$EXTRA"

echo "== build boot_a"
env PAYLOAD="$BUILD/payload.bin" \
	bash "$REPO/proven-loader/build-posix.sh" "$BUILD"
cp -f "$BUILD/loader-boot.img" "$OUT/loader-boot.img"
cp -f "$BUILD/payload.bin" "$OUT/payload.img"

echo "== static gate"
python3 "$REPO/scripts/check-proven-route.py" \
	--boot "$OUT/loader-boot.img" \
	--root "$ROOT_STAGE" \
	--extents "$EXTENTS" \
	--fw-extents "$FW_EXTENTS" \
	--adt-tools "$REPO/proven-loader/tools" \
	--json-out "$OUT/boot-check.json"

echo "== root delta"
python3 "$REPO/scripts/diff-pinned-root.py" \
	--base "$BASE_ROOT" --target "$ROOT_STAGE" --extents "$EXTENTS" \
	--userdata-first-lba "$USERDATA_FIRST" \
	--userdata-last-lba "$USERDATA_LAST" \
	--out "$OUT/root-delta.json"
rm -rf "$OUT/root-delta"
python3 "$REPO/scripts/extract-root-delta.py" \
	--report "$OUT/root-delta.json" --base "$BASE_ROOT" --target "$ROOT_STAGE" \
	--out-dir "$OUT/root-delta"

echo "== publish patched root"
mkdir -p "$(dirname "$ROOT")"
if [[ -e $ROOT ]]; then
	staged_sha=$(sha256sum "$ROOT_STAGE" | awk '{print $1}')
	published_sha=$(sha256sum "$ROOT" | awk '{print $1}')
	[[ $staged_sha == "$published_sha" ]] || {
		echo "refusing to overwrite a different published root: $ROOT" >&2
		exit 1
	}
else
	cp --sparse=always "$ROOT_STAGE" "$ROOT"
fi

echo "== ready"
sha256sum "$ROOT_STAGE" "$ROOT" "$OUT/loader-boot.img" "$OUT/payload.img" \
	"$OUT/boot-check.json" "$OUT/root-delta.json"
