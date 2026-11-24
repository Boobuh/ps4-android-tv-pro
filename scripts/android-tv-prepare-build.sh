#!/usr/bin/env bash
# One-time: clone deps and run android-tv-ps4 prepare-build.py (Linux x86_64 or Docker).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ATV="${ROOT}"
REL="${ATV}/releases/release-1.0"
DEPS="${ROOT}/build/android-tv-deps"
OUT="${ROOT}/build/android-tv-prepared"
SDK="${OO_PS4_TOOLCHAIN:-${ROOT}/vendor/OpenOrbis/PS4Toolchain}"

mkdir -p "$DEPS"
[[ -d "$SDK" ]] || { echo "Missing OpenOrbis at $SDK"; exit 1; }

clone_dep() {
  local url="$1" dir="$2" rev="$3"
  [[ -d "$DEPS/$dir/.git" ]] || git clone "$url" "$DEPS/$dir"
  git -C "$DEPS/$dir" fetch --depth 1 origin "$rev" 2>/dev/null || true
  git -C "$DEPS/$dir" checkout --detach "$rev"
}

clone_dep https://github.com/sleirsgoevy/ps4-libjbc.git libjbc 4dd18714fa7af7e15813d6a11537b60bb8c6f79c
clone_dep https://github.com/Scene-Collective/ps4-payload-sdk.git payload-sdk b7326416c23ce14639e9180a24093bdc5eedb579

python3 "$REL/prepare-build.py" \
  --sdk "$SDK" \
  --libjbc "$DEPS/libjbc" \
  --payload-sdk "$DEPS/payload-sdk" \
  --output "$OUT"

echo "Prepared: $OUT"