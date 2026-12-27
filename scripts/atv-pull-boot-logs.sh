#!/usr/bin/env bash
# Pull the console's Android TV boot logs and print the HDMI-failsafe margin
# (the one procedure; read-only on the logs).
#   bash scripts/atv-pull-boot-logs.sh [OUTDIR]     # default tmp/boot-logs/<time>
#
# Routes, picked like android-tv-upload-pkg.sh:
#  ftp — Orbis running: GoldHEN FTP, user/app/ps4-android/logs.
#  ssh — Android running: root SSH, mount the already-open Orbis user partition
#        (/dev/block/dm-0, same mount as the upload), copy, unmount.
# Then scripts/atv-boot-timing.sh on the copy. Prints no addresses.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Hosts and the Orbis mount point: the same file the upload reads.
# shellcheck source=lib/atv-console-hosts.sh
source "$ROOT/scripts/lib/atv-console-hosts.sh"
OUT="${1:-$ROOT/tmp/boot-logs/$(date +%Y%m%d-%H%M%S)}"
LOGS=app/ps4-android/logs
# early-boot-scratch.log and handoff-armed.log are all a death before /init leaves.
FILES="cmdline.txt progress.log display-ready.log setup.log android-stages.log launcher.log running.log animation-display.log dmesg.txt kernel.log early-boot-scratch.log handoff-armed.log pre-jump-summary.log"
mkdir -p "$OUT"
if nc -z -G 3 "$ORBIS_HOST" "$PORT" 2>/dev/null; then
	echo "Orbis FTP $ORBIS_HOST:$PORT -> $OUT"
	for f in $FILES; do
		curl -sf --connect-timeout 5 -m 120 "ftp://$ORBIS_HOST:$PORT/user/$LOGS/$f" -o "$OUT/$f" || rm -f "$OUT/$f"
	done
elif nc -z -G 3 "$ANDROID_HOST" 5555 2>/dev/null; then
	echo "Android SSH $ANDROID_HOST (Orbis user partition) -> $OUT"
	ssh_() { bash "$ROOT/scripts/ps4-android-ssh.sh" "$1"; }
	ssh_ "set -e; mkdir -p $MNT; grep -q ' $MNT ' /proc/mounts || mount -t ufs -o ufstype=ufs2,noatime /dev/block/dm-0 $MNT; test -d $MNT/$LOGS"
	for f in $FILES; do
		ssh_ "cat $MNT/$LOGS/$f" > "$OUT/$f" 2>/dev/null || rm -f "$OUT/$f"
	done
	ssh_ "cd /; umount $MNT"
else
	echo "console not reachable (Orbis FTP $ORBIS_HOST:$PORT and Android adb $ANDROID_HOST:5555 both silent)" >&2
	exit 1
fi
for f in "$OUT"/*; do [[ -s $f ]] || rm -f "$f"; done
echo "files: $(cd "$OUT" && ls | tr '\n' ' ')"
bash "$ROOT/scripts/atv-boot-timing.sh" "$OUT"
