#!/usr/bin/env bash
# Extract assets/linux.elf from Android-TV-for-PS4 PKG (needs OpenOrbis PkgTool.Core).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="${1:-$ROOT/downloads/Android-TV-for-PS4-1.1-b132.pkg}"
OUT="${ROOT}/build/android-tv-assets"
TOOL="${OO_PS4_TOOLCHAIN:-$ROOT/vendor/OpenOrbis/PS4Toolchain}/bin/linux/PkgTool.Core"
EXTRACT="${ROOT}/build/android-tv-pkg-extract"

[[ -f "$PKG" ]] || { echo "Put PKG at: $PKG"; exit 1; }
[[ -x "$TOOL" ]] || { echo "Missing $TOOL"; exit 1; }

rm -rf "$EXTRACT"
mkdir -p "$EXTRACT" "$OUT"
"$TOOL" pkg_extract "$PKG" "$EXTRACT"

for root in "$EXTRACT/uroot/assets" "$EXTRACT/assets" "$EXTRACT"; do
  if [[ -f "$root/linux.elf" ]]; then
    cp "$root/linux.elf" "$OUT/"
    echo "linux.elf -> $OUT/linux.elf ($(wc -c < "$OUT/linux.elf") bytes)"
    sha256sum "$OUT/linux.elf"
    exit 0
  fi
done
echo "linux.elf not found in extract tree"; find "$EXTRACT" -name linux.elf 2>/dev/null | head
exit 1