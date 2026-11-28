#!/usr/bin/env bash
# Upload custom Android-TV PKG to PS4 /data/pkg/ via GoldHEN FTP.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="${1:-$ROOT/build/android-tv-dist/Android-TV-for-PS4.pkg}"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
DEST="${ATV_PKG_FTP_NAME:-Android-TV-baikal-kernel.pkg}"

[[ -f "$PKG" ]] || { echo "Missing $PKG — run scripts/android-tv-docker-release.sh"; exit 1; }
echo "Uploading $(basename "$PKG") ($(wc -c < "$PKG") bytes) -> ftp://$HOST:$PORT/data/pkg/$DEST"
curl -f --progress-bar -T "$PKG" "ftp://${HOST}:${PORT}/data/pkg/${DEST}"
echo "Done. Required: GoldHEN Package Installer → install this PKG → open Android TV once (FTP alone does not refresh boot/)."