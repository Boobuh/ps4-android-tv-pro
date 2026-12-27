#!/usr/bin/env bash
# Pre-ship checklist step 3 (docs/BAIKAL-PRO-ANDROID-ROADMAP.md §12.0.1):
# byte-diff every boot artifact of the fresh build against the last BOOTING build
# and print the bundled payload size. Every difference must be intentional —
# b283-b288 died from "harmless" differences (stamp length, initramfs repack).
#   bash scripts/atv-diff-vs-known-good.sh [known-good-package-dir]
# Default reference: build/known-good/package (copy a booting build's
# build/android-tv-package there; b287 = first known-good built on this account).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REF="${1:-${ATV_KNOWN_GOOD_PKG_DIR:-$ROOT/build/known-good/package}}"
NEW="$ROOT/build/android-tv-package"
source "$ROOT/scripts/atv-boot-limits.env"
[[ -d "$REF" ]] || { echo "known-good reference missing: $REF" >&2; exit 2; }
diffs=0
for f in assets/bzImage-baikal assets/initramfs.cpio.xz assets/bootargs.txt assets/vram.txt \
	assets/linux.elf kexec/PS4_11_00/kexec.bin eboot.bin; do
	a=$(shasum -a 256 "$REF/$f" 2>/dev/null | cut -c1-12); b=$(shasum -a 256 "$NEW/$f" 2>/dev/null | cut -c1-12)
	sa=$(wc -c <"$REF/$f" 2>/dev/null | tr -d ' '); sb=$(wc -c <"$NEW/$f" 2>/dev/null | tr -d ' ')
	if [[ "$a" == "$b" ]]; then
		printf 'SAME  %-28s %s\n' "$f" "$a"
	else
		printf 'DIFF  %-28s ref=%s (%s B)  new=%s (%s B)\n' "$f" "$a" "$sa" "$b" "$sb"; diffs=$((diffs+1))
	fi
done
pl=$(grep -m1 'Bundled GoldHEN payload' "$ROOT/tmp/android-tv-release-build.log" 2>/dev/null | sed -E 's/.*payload: ([0-9]+) bytes.*/\1/')
echo "bundled payload: ${pl:-unknown} bytes (known-good $ATV_LIMIT_PAYLOAD_BYTES)"
[[ "${pl:-}" == "$ATV_LIMIT_PAYLOAD_BYTES" ]] || echo "WARNING: payload size differs from known-good — boot-test before shipping"
echo "differences: $diffs  (eboot.bin always differs by stamp; anything else must be an intended change)"
