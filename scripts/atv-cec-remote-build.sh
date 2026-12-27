#!/usr/bin/env bash
# Build the static atv-cec-remote helper (TV remote over HDMI-CEC -> Android keys).
# Output: build/runtime-tools/atv-cec-remote (x86_64, static, runs on Android).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/releases/release-1.0/tools/atv-cec-remote"
OUT="$ROOT/build/runtime-tools"
mkdir -p "$OUT"; rm -f "$OUT/atv-cec-remote"
docker run -i --rm --platform=linux/amd64 -v "$SRC:/src:ro" -v "$OUT:/out" \
	-e DEBIAN_FRONTEND=noninteractive ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y gcc libc6-dev linux-libc-dev file </dev/null >/dev/null 2>&1
gcc -static -O2 -Wall -Wextra -Werror -o /out/atv-cec-remote /src/atv-cec-remote.c
strip /out/atv-cec-remote
file /out/atv-cec-remote
INNER
ls -la "$OUT/atv-cec-remote"
