#!/bin/bash
# Read-only alignment check for the E-drive workspace and its WSL build tree.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=wsl-env.sh
source "$SCRIPT_DIR/wsl-env.sh"

TREE=$(resolve_unixnu_tree "${UNIXNU:-}") || {
  echo 'FAIL  UniXNU tree not found (set UNIXNU or pass a path to the build scripts)' >&2
  exit 1
}
UEFI=$(resolve_uefi_tree "${UNIXNU_UEFI:-}") || {
  echo 'FAIL  nx741j UEFI tree not found (set UNIXNU_UEFI)' >&2
  exit 1
}
ARTIFACTS=$(resolve_artifact_dir "${UNIXNU_ARTIFACTS:-}")

echo "kernel_tree=$TREE"
echo "uefi_tree=$UEFI"
echo "artifact_dir=$ARTIFACTS"
echo "cpu=$(nproc)"
echo "memory_kib=$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
echo "wsl_vhdx=$(test -f /mnt/e/wsl/Ubuntu/ext4.vhdx && echo present || echo missing)"
TOOLCHAIN=${UNIXNU_TOOLCHAIN:-/opt/unixnu-linux}
echo "toolchain_root=$TOOLCHAIN"
echo "toolchain_clang=$(test -x "$TOOLCHAIN/llvm/bin/clang" && echo present || echo missing)"
for tool in python3 dtc qemu-system-aarch64 clang llvm-ar apfsutil apfs-fuse \
	mkfs.hfsplus fsck.hfsplus mcopy mdir sha256sum; do
  if command -v "$tool" >/dev/null 2>&1; then
    printf '%s=%s\n' "$tool" "$(command -v "$tool")"
  else
    printf '%s=missing\n' "$tool"
  fi
done

HFS_KO=${HFSPLUS_KO:-/opt/work/wslk-6.18.58.1/fs/hfsplus/hfsplus.ko}
if grep -qw hfsplus /proc/filesystems; then
	echo 'hfsplus=loaded'
elif test -f "$HFS_KO"; then
	echo "hfsplus=module:$HFS_KO"
else
	echo 'hfsplus=missing'
fi

LIVE_DTB=/mnt/e/default-workspace/z80u-collect/stock/dt/live_fdt.dtb
D22AP_ADT=/mnt/e/default-workspace/z80u-collect/repos/nx741j/tools/d22ap_raw.adt
EXTENTS=/mnt/e/default-workspace/z80u-collect/_tmp/nx741j-iosroot-extents-20261122.json
ROOT_IMAGE=/mnt/e/default-workspace/z80u-collect/iosroot-artifacts/iosroot-NX741J-20H392-20261122.img
critical_missing=0
for input in "$LIVE_DTB" "$D22AP_ADT" "$EXTENTS" "$ROOT_IMAGE"; do
	if test -f "$input"; then
		printf 'present=%s\n' "$input"
	elif test "$input" = "$ROOT_IMAGE"; then
		printf 'rebuildable=%s (scripts/build-proven-route.sh uses the original IPSW)\n' "$input"
	else
		printf 'FAIL missing=%s\n' "$input"
		critical_missing=1
	fi
done
if test "$critical_missing" -ne 0; then
	echo 'FAIL  required live-DTB, D22AP or extent input is missing' >&2
	exit 1
fi

test -f "$TREE/unixnu" || { echo 'FAIL  unixnu entry point missing' >&2; exit 1; }
test -f "$TREE/unixnu.local.toml" || { echo 'FAIL  unixnu.local.toml missing' >&2; exit 1; }
test -f "$TREE/../UniXNU-nx741j/board.toml" || echo 'NOTE  device copy is not next to the build tree; pass -D explicitly'
echo 'PASS  paths resolve; build is ready for the QEMU gate'
