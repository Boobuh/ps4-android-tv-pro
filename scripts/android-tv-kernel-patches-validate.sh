#!/usr/bin/env bash
# Fail-fast: lint all .patch files, then apply full Baikal policy on a clean tree (no compile).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/atv-kernel-patch-flow.sh
source "$ROOT/scripts/lib/atv-kernel-patch-flow.sh"
REL="${ROOT}/releases/release-1.0"

echo "=== Patch file lint (syntax) ==="
atv_kernel_lint_patch_files "$REL"

LOG="${1:-$ROOT/tmp/android-tv-kernel-patches-validate.log}"
if [[ "$(uname -s)" != Linux ]]; then
	echo "=== Patch apply check (Linux Docker) ==="
	ATV_KERNEL_FAST=0 ATV_KERNEL_PATCHES_ONLY=1 \
		bash "$ROOT/scripts/android-tv-kernel-docker-run.sh" "$LOG"
	echo "=== Patch validation passed ==="
	exit 0
fi

export ATV_KERNEL_FAST=0 ATV_KERNEL_PATCHES_ONLY=1
exec bash "$ROOT/scripts/android-tv-kernel-baikal-build.sh" 2>&1 | tee "$LOG"