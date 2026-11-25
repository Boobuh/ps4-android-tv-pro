#!/usr/bin/env bash
# Set boot/boot-profile.txt on the console (FTP). Use profile 0 before UART capture.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_HOST:-10.0.1.23}"
PORT="${PS4_FTP_PORT:-2121}"
PROFILE="${1:-}"

if [[ -z "$PROFILE" ]] || [[ ! "$PROFILE" =~ ^[0-5]$ ]]; then
  echo "Usage: $0 <0-5>"
  echo "  0 = bootargs.txt + vram.txt (UART in bootargs — best for serial)"
  echo "  1 = neocine-like 4G VRAM (no uart in embed — poor for serial-only)"
  echo "  5 = diag embed + 4G VRAM"
  exit 1
fi

TMP="$(mktemp)"
printf '%s' "$PROFILE" >"$TMP"
curl -sf --connect-timeout 10 -T "$TMP" "ftp://${HOST}:${PORT}/user/app/ps4-android/boot/boot-profile.txt"
rm -f "$TMP"
echo "Set boot-profile.txt to $PROFILE on ${HOST}:${PORT}"