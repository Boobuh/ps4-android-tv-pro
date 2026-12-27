#!/usr/bin/env bash
# Build every static helper in releases/release-1.0/tools/<name>/<name>.c (the
# one procedure), x86_64, static, so they run on Android with no libraries.
# A tool that needs libraries lists them in <name>/<name>.libs (linked statically
# from Ubuntu's -dev packages, e.g. atv-pad-audio: libopus, libsbc).
# Output: build/runtime-tools/<name>. The tools the HDD overlay ships (SHIPPED)
# are also copied to releases/release-1.0/hdd-overlay/system/bin/, so the
# committed binaries always come from the committed sources.
#   usage: atv-runtime-tools-build.sh            (every tool)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/releases/release-1.0/tools"
OUT="$ROOT/build/runtime-tools"
BIN="$ROOT/releases/release-1.0/hdd-overlay/system/bin"
# Proven on the console (Bluetooth, b299 2026-12-27); the rest are experiment tools.
SHIPPED="atv-wlanbt-power atv-hci"
mkdir -p "$OUT"
docker run -i --rm --platform=linux/amd64 -v "$SRC:/src:ro" -v "$OUT:/out" \
	-e DEBIAN_FRONTEND=noninteractive ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y gcc libc6-dev linux-libc-dev file libopus-dev libsbc-dev </dev/null >/dev/null 2>&1
for d in /src/*/; do
	n=$(basename "$d")
	[ -f "$d/$n.c" ] || continue
	rm -f "/out/$n"
	libs=""
	[ -f "$d/$n.libs" ] && libs=$(cat "$d/$n.libs")
	# shellcheck disable=SC2086  # one word per library
	gcc -static -O2 -Wall -Wextra -Werror -o "/out/$n" "$d/$n.c" $libs
	strip "/out/$n"
	file "/out/$n"
done
INNER
for n in $SHIPPED; do
	[[ -x "$OUT/$n" ]] || { echo "missing $OUT/$n" >&2; exit 1; }
	cp "$OUT/$n" "$BIN/$n"
	echo "shipped: $BIN/$n ($(wc -c < "$BIN/$n") B)"
done
