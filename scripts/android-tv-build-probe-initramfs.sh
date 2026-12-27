#!/usr/bin/env bash
# Replace initramfs.cpio.xz with probe cpio: trimmed full initrd + b178 /init (bootstrap discriminator).
# Does NOT update runtime-inputs.json / runtime/manifest.json — those pins stay on the full parent.
# Release with: ATV_INITRAMFS_PROBE=1 (auto-skips full repack) or ATV_SKIP_INITRAMFS_REPACK=1.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
ASSETS="$ROOT/build/android-tv-assets"
FULL="$ASSETS/initramfs.cpio.xz"
PROBE_INIT="$ROOT/releases/release-1.0/runtime-probe/init"
META="$ROOT/tmp/android-tv-initramfs-backup"
BACKUP="$META/initramfs.cpio.xz.android-full"
STAMP="$META/.initramfs-probe-b178"
mkdir -p "$META"

[[ -f "$FULL" ]] || { echo "Missing $FULL" >&2; exit 1; }
[[ -f "$PROBE_INIT" ]] || { echo "Missing $PROBE_INIT" >&2; exit 1; }
command -v cpio >/dev/null 2>&1 || { echo "cpio required" >&2; exit 1; }
command -v xz >/dev/null 2>&1 || { echo "xz required (source scripts/lib/repo-path.sh / install xz)" >&2; exit 1; }

# Never backup a probe over the full parent.
if [[ -f "$STAMP" ]] && [[ ! -f "$BACKUP" ]]; then
	echo "Probe stamp present but full backup missing: $BACKUP" >&2
	exit 1
fi
if [[ ! -f "$BACKUP" ]]; then
	# Refuse to snapshot an already-stripped tree as "full".
	if ! grep -q '^usr/sbin/androidtv-ps4-start$' < <(xz -dc "$FULL" | cpio -t 2>/dev/null); then
		echo "Current initramfs looks stripped and no full backup exists." >&2
		echo "Restore a known-good full cpio to $BACKUP first." >&2
		exit 1
	fi
	cp -p "$FULL" "$BACKUP"
	echo "Saved full initramfs → $BACKUP"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
if grep -q no-absolute-filenames <<<"$(cpio --help 2>&1)"; then
	xz -dc "$BACKUP" | (cd "$WORK" && cpio -id --no-absolute-filenames)
else
	xz -dc "$BACKUP" | (cd "$WORK" && cpio -id)
fi

install -m 0755 "$PROBE_INIT" "$WORK/init"

rm -rf \
	"${WORK:?}/system" "${WORK:?}/opt" "${WORK:?}/vendor" "${WORK:?}/data" \
	"${WORK:?}/etc" "${WORK:?}/lib/modules" "${WORK:?}/usr" 2>/dev/null || true

(
	cd "$WORK"
	find . | cpio -o -H newc 2>/dev/null
) | xz -9 -c >"$FULL.new"
mv "$FULL.new" "$FULL"
date -u +%Y-%m-%dT%H:%M:%SZ >"$STAMP"
echo "OK probe initramfs $(wc -c <"$FULL") bytes → $FULL"