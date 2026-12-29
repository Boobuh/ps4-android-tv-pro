#!/usr/bin/env bash
# Build the standalone reboot GoldHEN BinLoader payloads, reproducibly, with the
# SAME freestanding recipe as releases/release-1.0/build-payload.py (one source
# of truth for how a payload is compiled/linked). Two payloads:
#
#   warm-reboot-payload.bin  sceKernelReboot() — clean restart to the NORMAL
#                            system (no Safe Mode). Mirrors boot-payload.c's
#                            payload_warm_reboot_orbis(). Use this by default.
#   reboot-payload.bin       raw sys_reboot(RB_POWERCYCLE) — true cold
#                            power-cycle, but comes up in SAFE MODE first.
#
# Deliver with: nc <orbis-host> 9090 < build/reboot-payload/<name>.bin
#
# Usage: bash scripts/atv-build-reboot-payload.sh
# Needs the prepared probe objects (build/android-tv-prepared/payload/*.o); if
# missing, run scripts/android-tv-prepare-build.sh (or any release build) first.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source scripts/lib/docker-env.sh
ATV_DOCKER_UBUNTU_IMAGE="${ATV_DOCKER_UBUNTU_IMAGE:-ps4-android-tv-pro/android-tv-build:24.04-v5}"

REL=releases/release-1.0
PROBE=build/android-tv-prepared/payload
LINKER=$REL/helpers/linker.x
OUT=build/reboot-payload
for o in kernel module file syscall start memory; do
	[[ -f "$PROBE/$o.o" ]] || { echo "ERROR: missing probe object $PROBE/$o.o — run scripts/android-tv-prepare-build.sh" >&2; exit 2; }
done
[[ -f "$LINKER" ]] || { echo "ERROR: missing linker $LINKER" >&2; exit 2; }
mkdir -p "$OUT"

# Exactly build-payload.py's flags.
FLAGS='-Os -ffreestanding -fno-builtin -fno-stack-protector -fno-asynchronous-unwind-tables -mno-red-zone -mno-sse -mno-sse2 -mno-mmx -msoft-float -masm=intel -march=btver2 -fPIE -Wall -Wextra'

build_one() {
	local src="$1" stem="$2"
	echo "== $stem ($src)"
	docker run --rm --platform linux/amd64 --user root -v "$ROOT:/work" -w /work \
		"$ATV_DOCKER_UBUNTU_IMAGE" bash -lc "
set -e
gcc $FLAGS -I $PROBE -I $REL/loader-source/linux/ps4-kexec-common \
    -c $REL/source/$src -o $OUT/$stem.o
readelf -r $OUT/$stem.o | grep -q R_X86_64_64 && { echo 'ERROR: absolute reloc in $stem.o'; exit 1; } || true
ld -T $LINKER --gc-sections --build-id=none -z noexecstack --no-warn-rwx-segments \
    -o $OUT/$stem.elf \
    $PROBE/kernel.o $PROBE/module.o $PROBE/file.o $PROBE/syscall.o \
    $OUT/$stem.o $PROBE/start.o $PROBE/memory.o
objcopy -O binary $OUT/$stem.elf $OUT/$stem.bin
readelf -r $OUT/$stem.elf | grep -q 'There are no relocations' || { echo 'ERROR: $stem.elf has relocations'; exit 1; }
"
	local n sha
	n=$(wc -c <"$OUT/$stem.bin" | tr -d ' ')
	sha=$(shasum -a 256 "$OUT/$stem.bin" | cut -d' ' -f1)
	(( n > 0 && n < 1024*1024 )) || { echo "ERROR: $stem.bin size $n out of range" >&2; exit 1; }
	echo "   $stem.bin: $n B  sha256 $sha"
}

build_one warm-reboot-payload.c warm-reboot-payload
build_one reboot-payload.c      reboot-payload
echo "OK: payloads in $OUT/"
