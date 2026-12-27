#!/usr/bin/env bash
# Upload an Android-TV PKG to the PS4's Orbis /data/pkg/ (the one upload procedure).
#   bash scripts/android-tv-upload-pkg.sh [PKG]          # auto: FTP if Orbis is up, else Android SSH
#   ATV_UPLOAD_VIA=ftp|ssh bash scripts/android-tv-upload-pkg.sh [PKG]
#
# Routes:
#  ftp — GoldHEN FTP (Orbis running). Orbis writes its own drive.
#  ssh — Android running: root SSH into Android (scripts/ps4-android-ssh.sh),
#        mount the already-open Orbis user partition (/dev/block/dm-0, UFS2) at
#        /data/local/tmp/ps4u (same block device -> Linux reuses the host's
#        superblock), stream to <name>.part, verify sha256, mv, sync, unmount.
#        Proven with b295 (2026-12-27). The PKG is installed from Orbis either way.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="${1:-$ROOT/build/android-tv-dist/Android-TV-for-PS4.pkg}"
# Hosts, SSH options and the Orbis mount point: one place for this and the progress display.
# shellcheck source=lib/atv-console-hosts.sh
source "$ROOT/scripts/lib/atv-console-hosts.sh"
DEST="${ATV_PKG_FTP_NAME:-$(basename "$PKG")}"
VIA="${ATV_UPLOAD_VIA:-auto}"

[[ -f "$PKG" ]] || { echo "Missing $PKG — run scripts/atv-build-k1.sh"; exit 1; }
if [[ "$VIA" == auto ]]; then
	if nc -z -G 3 "$ORBIS_HOST" "$PORT" 2>/dev/null; then VIA=ftp; else VIA=ssh; fi
fi
SIZE=$(wc -c < "$PKG" | tr -d ' ')
# Progress: a plain line every 15 s for either route (scripts/atv-upload-progress.sh).
progress() { ATV_UPLOAD_PID=$$ bash "$ROOT/scripts/atv-upload-progress.sh" "$PKG" "$VIA" 15 & PROGRESS=$!; }
# wait: no "Terminated" job line. "|| true": the stopped job's status (143) must not end
# this set -e script right after the transfer, before the sha256 check (b308 upload).
stop_progress() { if [[ -n ${PROGRESS:-} ]]; then kill "$PROGRESS" 2>/dev/null || true; wait "$PROGRESS" 2>/dev/null || true; fi; PROGRESS=; return 0; }
trap stop_progress EXIT

case "$VIA" in
ftp)
	echo "Uploading $(basename "$PKG") ($SIZE bytes) -> ftp://$ORBIS_HOST:$PORT/data/pkg/$DEST"
	progress
	curl -f -s -S -T "$PKG" "ftp://${ORBIS_HOST}:${PORT}/data/pkg/${DEST}"
	stop_progress
	;;
ssh)
	SHA=$(shasum -a 256 "$PKG" | cut -d' ' -f1)
	echo "Uploading $(basename "$PKG") ($SIZE bytes) -> Android root SSH $ANDROID_HOST -> Orbis /data/pkg/$DEST"
	# Starts dropbear via adb root if needed, then mounts the Orbis user partition.
	bash "$ROOT/scripts/ps4-android-ssh.sh" "set -e; mkdir -p $MNT; grep -q ' $MNT ' /proc/mounts || mount -t ufs -o ufstype=ufs2,noatime /dev/block/dm-0 $MNT; test -d $MNT/data/pkg"
	# Resume a stalled upload (busy console, 2026-12-27): append from the bytes already
	# written; the sha256 check below covers the whole file either way.
	have=$(ssh "${SSH_OPTS[@]}" "root@$ANDROID_HOST" "stat -c %s '$MNT/data/pkg/$DEST.part' 2>/dev/null || echo 0" | tr -d '\r')
	progress
	if [[ $have =~ ^[0-9]+$ ]] && (( have > 0 && have < SIZE )); then
		echo "Resuming at byte $have of $SIZE"
		tail -c +"$((have + 1))" "$PKG" | ssh "${SSH_OPTS[@]}" "root@$ANDROID_HOST" "cat >> '$MNT/data/pkg/$DEST.part'"
	else
		ssh "${SSH_OPTS[@]}" "root@$ANDROID_HOST" "cat > '$MNT/data/pkg/$DEST.part'" < "$PKG"
	fi
	stop_progress
	ssh "${SSH_OPTS[@]}" "root@$ANDROID_HOST" "set -e; cd $MNT/data/pkg; s=\$(sha256sum '$DEST.part' | cut -d' ' -f1); echo remote=\$s; [ \"\$s\" = $SHA ] || { rm -f '$DEST.part'; echo 'sha256 mismatch; partial removed'; exit 1; }; chmod 777 '$DEST.part'; mv -f '$DEST.part' '$DEST'; sync; ls -la '$DEST'; cd /; umount $MNT"
	echo "sha256 verified: $SHA"
	;;
*) echo "ATV_UPLOAD_VIA must be auto, ftp or ssh"; exit 1 ;;
esac
echo "Done. Required: GoldHEN Package Installer → install this PKG → open Android TV once (upload alone does not refresh boot/)."
