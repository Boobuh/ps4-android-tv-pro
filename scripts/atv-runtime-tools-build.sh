#!/usr/bin/env bash
# Build every static helper in releases/release-1.0/tools/<name>/<name>.c (the
# one procedure), x86_64, static, so they run on Android with no libraries.
# A tool that needs libraries lists them in <name>/<name>.libs (linked statically
# from Ubuntu's -dev packages, e.g. atv-pad-audio: libopus, libsbc).
# A tool named lib* is a shared library for an Android (bionic) process instead
# (b309: libbt-vendor, loaded by the Bluetooth HAL): no glibc start files and no
# libc.so.6; DT_NEEDED on bionic's libc.so, libdl.so and liblog.so (empty stubs
# here, the real ones on Android); NODELETE, so a dlclose never unmaps it.
# Output: build/runtime-tools/<name> (lib*: <name>.so). The tools the HDD overlay
# ships (SHIPPED) are also copied to releases/release-1.0/hdd-overlay/system/bin/
# (lib*: system/lib64/), so the committed binaries always come from the
# committed sources.
#   usage: atv-runtime-tools-build.sh            (every tool)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/releases/release-1.0/tools"
OUT="$ROOT/build/runtime-tools"
BIN="$ROOT/releases/release-1.0/hdd-overlay/system/bin"
# Proven on the console (Bluetooth, b299 2026-12-27; libbt-vendor, b309 2026-12-28:
# pairing gate and no sniff; atv-pad-audio, b309 2026-12-28: DualSense speaker, the
# router draining the loopback to the pad, and HDMI+pad fan-out 74 s with 0 gaps,
# all live on the running console). The audio picker (atv-audio-out) uses the router.
SHIPPED="atv-wlanbt-power atv-hci libbt-vendor atv-pad-audio"
mkdir -p "$OUT"
docker run -i --rm --platform=linux/amd64 -v "$SRC:/src:ro" -v "$OUT:/out" \
	-e DEBIAN_FRONTEND=noninteractive ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y gcc libc6-dev linux-libc-dev file libopus-dev libsbc-dev </dev/null >/dev/null 2>&1
mkdir -p /stubs
for l in c dl log; do
	gcc -shared -nostdlib -Wl,-soname,lib$l.so -o /stubs/lib$l.so -x c /dev/null
done
for d in /src/*/; do
	n=$(basename "$d")
	[ -f "$d/$n.c" ] || continue
	case $n in
	lib*)
		rm -f "/out/$n.so"
		gcc -shared -fPIC -O2 -Wall -Wextra -Werror -nostdlib -fno-stack-protector \
			-fvisibility=hidden -Wl,-z,nodelete -Wl,-z,now -Wl,--hash-style=both \
			-Wl,-soname,"$n.so" -o "/out/$n.so" "$d/$n.c" \
			-L/stubs -Wl,--no-as-needed -lc -ldl -llog
		strip --strip-unneeded "/out/$n.so"
		readelf -d "/out/$n.so" | grep -q NODELETE || { echo "$n.so: not NODELETE" >&2; exit 1; }
		if readelf -d "/out/$n.so" | grep -q 'libc.so.6'; then echo "$n.so: needs glibc" >&2; exit 1; fi
		file "/out/$n.so"
		continue
		;;
	esac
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
	case $n in
	lib*) src="$OUT/$n.so"; dst="$BIN/../lib64/$n.so"; mkdir -p "$BIN/../lib64" ;;
	*) src="$OUT/$n"; dst="$BIN/$n" ;;
	esac
	[[ -f "$src" ]] || { echo "missing $src" >&2; exit 1; }
	cp "$src" "$dst"
	echo "shipped: $dst ($(wc -c < "$dst") B)"
done
