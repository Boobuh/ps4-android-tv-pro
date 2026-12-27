#!/usr/bin/env bash
# Verify shipped bzImage-baikal contains Baikal bring-up markers (use vmlinux — strings are xz/gzip in bzImage).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BZ="${1:-$ROOT/build/android-tv-kernel/bzImage-baikal}"
DOCKER_IMAGE="${ATV_DOCKER_IMAGE:-ps4-android-tv-pro/debian-bookworm-slim:quiet}"

[[ -f "$BZ" ]] || { echo "Missing $BZ"; exit 1; }
echo "bzImage: $BZ ($(wc -c <"$BZ") bytes)"

if docker volume inspect atv-kernel-out >/dev/null 2>&1; then
  docker run --rm --platform linux/amd64 -v atv-kernel-out:/out:ro "$DOCKER_IMAGE" bash -lc '
    [[ -f /out/vmlinux ]] || { echo "No /out/vmlinux in atv-kernel-out — run a kernel build first"; exit 2; }
    want=(
      "ATV early boot: start_kernel"
      "ATV early boot: setup_arch enter"
      "ATV early boot: baikal bpcie_probe"
      "bpcie_config_msi"
    )
    miss=0
    for w in "${want[@]}"; do
      if strings /out/vmlinux | grep -Fq "$w"; then
        echo "OK vmlinux: $w"
      else
        echo "MISSING vmlinux: $w"
        miss=$((miss + 1))
      fi
    done
    exit "$miss"
  '
  exit $?
fi

echo "WARN: no atv-kernel-out volume — raw bzImage string search often false-negative (compressed vmlinux)."
# b188: builtin earlycon string must be absent (x86 appends CONFIG_CMDLINE).
if grep -Eq 'earlycon=uart8250|C890E000' < <(strings "$BZ"); then
  echo "FAIL: bzImage still embeds earlycon/UART MMIO (b188)"
  exit 1
fi
echo "OK bzImage: no earlycon=uart8250 / C890E000 string"
exit 0