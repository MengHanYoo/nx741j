#!/usr/bin/env bash
# Build the NX741J boot menu for boot_b: out/bootmgr/boot-menu.img, a full
# partition image (menu + stock Android kernel + iOS slot + stock AVB vbmeta).
#
#   bootmgr/build.sh [--slot-from LOADER] [--stock FILE] [--wait-ms N] [--any-mode]
#
# --slot-from  fill the iOS slot from LOADER (default: the newest proven
#              loader-boot.img under out/proven-route); without it the slot is
#              empty ("iOS off") and the menu still boots Android
# --stock      the phone's stock boot_b, full partition copy
#              (default: the 2026-11-09 ZTE backup)
# --wait-ms    how long the line stays on the boot logo (default 5000)
# --any-mode   test build: draw the line in every boot mode, plus the decision
#              numbers (fastboot boot does not look like a normal power-on)
#
# Writes nothing to the phone. Flashing boot_b is a separate, reviewed step.
set -euo pipefail
cd "$(dirname "$0")"
B=$(pwd)
REPO=$(cd .. && pwd)

CC=${CC:-/usr/bin/clang}
LD=${LD:-/usr/bin/ld.lld}
READELF=${READELF:-/usr/bin/llvm-readelf}
NM=${NM:-/usr/bin/llvm-nm}
OBJCOPY=${OBJCOPY:-/usr/bin/llvm-objcopy}
PY=${PY:-/usr/bin/python3}

stock=${STOCK:-/mnt/e/Nubia_Flash_Brick/backup/ZTEToolBoxParBak_2026.11.09_14.05.38.363/images/boot_b.img}
loader=
extents=(
	"${IOSROOT_EXTENTS:-/mnt/e/default-workspace/z80u-collect/_tmp/nx741j-iosroot-extents-20261122.json}"
	"${IOSFW_EXTENTS:-$REPO/out/proven-route/rebuild-20261205/iosfw-extents.json}"
)
mk=()
while [ $# -gt 0 ]; do
	case $1 in
	--slot-from) loader=$2; shift 2 ;;
	--stock) stock=$2; shift 2 ;;
	--wait-ms) mk+=(--wait-ms "$2"); shift 2 ;;
	--any-mode) mk+=("$1"); shift ;;
	*) sed -n '2,18p' "$0"; exit 2 ;;
	esac
done
if [ -z "$loader" ]; then
	loader=$(ls -t "$REPO"/out/proven-route/*/loader-boot.img 2>/dev/null | head -1 || true)
fi
out=$B/out
mkdir -p "$out"
[[ -f $stock ]] || { echo "missing stock boot_b: $stock" >&2; exit 1; }

"$PY" -I prep.py "$stock" "$out"
if [ -n "$loader" ]; then
	[[ -f $loader ]] || { echo "missing loader: $loader" >&2; exit 1; }
	"$PY" -I slot.py "$loader" "$out/slot.img" \
		--label "$(basename "$loader") $(date +%Y%m%d-%H%M%S)" \
		--extents "${extents[@]}"
	mk+=(--slot "$out/slot.img")
fi

flags=(--target=aarch64-none-elf -O2 -ffreestanding -fno-builtin -nostdlib -fno-pic
	-fno-stack-protector -mgeneral-regs-only -mstrict-align -Wall -Wextra -Werror)
"$CC" "${flags[@]}" -c start.S -o "$out/start.o"
"$CC" "${flags[@]}" -DLINUX=\"$out/linux.Image\" -c blobs.S -o "$out/blobs.o"
"$CC" "${flags[@]}" -c menu.c -o "$out/menu.o"
if "$READELF" -r "$out/menu.o" | grep -q R_AARCH64_ABS; then
	echo "absolute relocation in menu.c" >&2
	exit 1
fi
"$LD" -T menu.ld --build-id=none "$out/start.o" "$out/menu.o" "$out/blobs.o" -o "$out/menu.elf"
if "$NM" -u "$out/menu.elf" | grep -q .; then
	echo "undefined symbols:" >&2
	"$NM" -u "$out/menu.elf" >&2
	exit 1
fi
"$OBJCOPY" -O binary "$out/menu.elf" "$out/Image"
"$PY" -I mkboot.py "$out" "$stock" "${mk[@]}"
