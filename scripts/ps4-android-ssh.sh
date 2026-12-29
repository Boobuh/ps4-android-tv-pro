#!/usr/bin/env bash
# Root SSH into Android TV running on the PS4 (dropbear on port 22).
#   bash scripts/ps4-android-ssh.sh            # interactive root shell
#   bash scripts/ps4-android-ssh.sh 'logcat -d | tail'
# If sshd is not running (e.g. after a reboot), starts it over adb root first.
# Key: tools/ssh/ps4_android_ed25519 (gitignored). Server: /data/local/ssh/dropbearmulti
# (static dropbear 2024.86 patched for Android: root -> /data/local/ssh, /system/bin/sh).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Single source of truth for console addresses, the SSH key and SSH_OPTS
# (incl. the write-stall keepalive) — shared with the PKG upload path.
# shellcheck source=scripts/lib/atv-console-hosts.sh
source "$ROOT/scripts/lib/atv-console-hosts.sh"
HOST="$ANDROID_HOST"
ADB="${ADB:-$ROOT/tools/dl-platform-tools/platform-tools/adb}"

if ! nc -z -G 3 "$HOST" 22 2>/dev/null; then
	echo "sshd not up on $HOST:22 — starting it via adb root…" >&2
	"$ADB" connect "$HOST:5555" >/dev/null
	"$ADB" -s "$HOST:5555" root >/dev/null 2>&1 || true
	sleep 3
	"$ADB" connect "$HOST:5555" >/dev/null
	"$ADB" -s "$HOST:5555" shell '/data/local/ssh/dropbearmulti dropbear -s -g -r /data/local/ssh/hostkey_ed25519 -p 22 -P /data/local/ssh/dropbear.pid'
	sleep 1
fi
exec ssh "${SSH_OPTS[@]}" "root@$HOST" "$@"
