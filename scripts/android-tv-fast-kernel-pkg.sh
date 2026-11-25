#!/usr/bin/env bash
# After bzImage-baikal changed: refresh payload CRCs + incremental release + PKG (skip slow kexec if cached).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="${ROOT}/tools/bin:${HOME}/.local/bin:${PATH:-}"
export ATV_RELEASE_INCREMENTAL="${ATV_RELEASE_INCREMENTAL:-1}"
export ATV_SKIP_INITRAMFS_REPACK="${ATV_SKIP_INITRAMFS_REPACK:-0}"

[[ -f "$ROOT/build/android-tv-kernel/bzImage-baikal" ]] || {
  echo "Missing kernel — run: bash scripts/android-tv-kernel-docker-run.sh" >&2
  exit 1
}

cp -f "$ROOT/build/android-tv-kernel/bzImage-baikal" "$ROOT/build/android-tv-assets/bzImage-baikal"
echo "ATV fast: payload CRCs…"
bash "$ROOT/scripts/android-tv-payload-only-rebuild.sh"
echo "ATV fast: incremental release + PKG…"
bash "$ROOT/scripts/android-tv-docker-release.sh" "$ROOT/tmp/android-tv-fast-release.log"