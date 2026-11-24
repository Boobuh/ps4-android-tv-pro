#!/usr/bin/env bash
# Kernel (Baikal CMDLINE + v60 display) → assets → initramfs repack → PKG.
# Wrapper: live polling + per-stage logs (see android-tv-build-live.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$ROOT/scripts/android-tv-build-live.sh" all