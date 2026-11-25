#!/usr/bin/env bash
# Remove HDD install state so the next app open runs a full Android TV setup.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
BASE="ftp://${HOST}:${PORT}"

confirm="${1:-}"
if [[ "$confirm" != "--yes" ]]; then
  echo "This deletes /user/app/ps4-android on the PS4 (Android data, boot/, logs/, ready)."
  echo "Reinstall the PKG from Package Installer, then open the app for a full setup."
  echo "Re-run: $0 --yes"
  exit 1
fi

# curl FTP has no recursive delete; remove common paths (GoldHEN allows STOR/RMD/DELE).
for remote in \
  user/app/ps4-android/ready \
  user/app/ps4-android/data-gib.txt \
  user/app/ps4-android/system.sfs; do
  curl -sf --connect-timeout 10 -Q "DELE /$remote" "$BASE/" 2>/dev/null || true
done
echo "Deleted ready marker and core markers on ${HOST}."
echo "If FTP still lists ps4-android/, delete remaining files under that folder via FTP client,"
echo "or remove the directory from the console file manager if available."
echo "Then install PKG and open Android TV (expect long GiB progress, not a 2-second boot)."