#!/usr/bin/env bash
# Build the NX741J SWEETXNU payload from an XNU Mach-O and the current
# root/firmware extent JSON. This is the boot_a route payload, not Mu.
#
#   ROOT_EXTENTS=... KERNEL=... build-payload.sh OUT [EXTRA_CMDLINE]
#
# Optional:
#   FW_EXTENTS=...       add /chosen pandora-fw-extents
#   TRUSTCACHE="a b"     raw/IM4P trust cache modules
#   D22AP_ADT=...        real iPhone X product tree
#   CPUS=8 RD=ufsroot0 DEBUG=0xc
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:?usage: build-payload.sh OUT [EXTRA_CMDLINE]}
EXTRA=${2:-}
KERNEL=${KERNEL:?set KERNEL to the prelinked XNU Mach-O}
ROOT_EXTENTS=${ROOT_EXTENTS:?set ROOT_EXTENTS to the pinfile JSON}
FW_EXTENTS=${FW_EXTENTS:-}
D22AP_ADT=${D22AP_ADT:-/opt/work/ipsw/d22ap.adt}
CPUS=${CPUS:-8}
RD=${RD:-ufsroot0}
DEBUG=${DEBUG:-0xc}

[[ -f $KERNEL ]] || { echo "missing kernel: $KERNEL" >&2; exit 1; }
[[ -f $ROOT_EXTENTS ]] || { echo "missing root extents: $ROOT_EXTENTS" >&2; exit 1; }
mkdir -p "$OUT"

ADT_ARGS=(--root-extents "$ROOT_EXTENTS")
[[ -z $FW_EXTENTS ]] || ADT_ARGS+=(--fw-extents "$FW_EXTENTS")

D22AP_ADT="$D22AP_ADT" python3 "$HERE/tools/mkadt_nx741j.py" \
	"$OUT/phone.adt" "${ADT_ARGS[@]}"

python3 "$HERE/tools/mkpayload.py" "$KERNEL" "$OUT/phone.adt" \
	"$OUT/payload.bin" \
	--cmdline "debug=$DEBUG serial=3 cpus=$CPUS keepsyms=1 -enable_kprintf_spam -noprogress rd=$RD $EXTRA"

if [[ -n ${TRUSTCACHE:-} ]]; then
	# TRUSTCACHE is intentionally split on whitespace into independent modules.
	read -r -a CACHES <<<"$TRUSTCACHE"
	python3 "$HERE/tools/addtrustcache.py" \
		"$OUT/payload.bin" "$OUT/payload-tc.bin" "${CACHES[@]}"
	mv "$OUT/payload-tc.bin" "$OUT/payload.bin"
fi

sha256sum "$KERNEL" "$OUT/phone.adt" "$OUT/payload.bin"
