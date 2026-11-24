#!/usr/bin/env bash
# Build pinned ps4-linux-loader v25.1 → linux.elf for Android TV asset bundle.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${ROOT}/build/android-tv-assets/linux.elf"
DEPS="${ROOT}/build/android-tv-deps/ps4-linux-loader"
REV=f70f43a60a973b3662daeb29c1f115d95408db93

mkdir -p "${ROOT}/build/android-tv-assets"
PINNED_URL="${ATV_LINUX_ELF_URL:-https://github.com/X-F1REBALL-X/PS4-Linux/releases/download/v1.0/linux-1024mb.elf}"
PINNED_SHA=623c3b68592437b612ede22a4fc1a6f1eef6b17c4b16a1270100ece04cb3c98f
if [[ "${ATV_LINUX_ELF_FROM_GITHUB:-1}" == 1 ]]; then
  mkdir -p "$(dirname "$OUT")"
  curl -fsSL -o "$OUT" "$PINNED_URL"
  sha=$(shasum -a 256 "$OUT" | awk '{print $1}')
  [[ "$sha" == "$PINNED_SHA" ]] || { echo "linux.elf SHA mismatch: $sha"; exit 1; }
  echo "Fetched $OUT ($(wc -c < "$OUT") bytes)"
  exit 0
fi
if [[ ! -d "$DEPS/.git" ]]; then
  git clone https://github.com/ps4-linux/ps4-linux-loader.git "$DEPS"
fi
git -C "$DEPS" fetch --depth 1 origin "$REV" 2>/dev/null || true
git -C "$DEPS" checkout --detach "$REV"
make -C "$DEPS" clean
make -C "$DEPS" FW=1100 linux-1024mb.elf
cp "$DEPS/linux-1024mb.elf" "$OUT"
echo "Built $OUT ($(wc -c < "$OUT") bytes)"
sha256sum "$OUT"