#!/usr/bin/env bash
# Remove installer's .verified markers so the next launch re-copies boot files from /app0/assets.
# Payload CRCs still come from the installed eboot — install a new PKG when the kernel changes.
set -euo pipefail
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
BASE="/user/app/ps4-android/boot"
for f in bzImage bzImage-baikal initramfs.cpio.xz bootargs.txt vram.txt; do
  path="${BASE}/${f}.verified"
  if curl -sf --connect-timeout 5 -m 15 "ftp://${HOST}:${PORT}${path}" >/dev/null 2>&1; then
    curl -sf -Q "DELE ${path}" "ftp://${HOST}:${PORT}/" && echo "removed ${path}" || echo "failed DELE ${path}"
  fi
done