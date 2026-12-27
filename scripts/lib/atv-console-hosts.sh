# shellcheck shell=bash
# Console addresses and the Android SSH options for the PKG upload and its
# progress display (one place; source after setting ROOT). Defaults are the
# LAN addresses of the dev console; override with PS4_HOST, PS4_FTP_PORT,
# PS4_ANDROID_HOST.
# shellcheck disable=SC2034  # read by the scripts that source this file
ORBIS_HOST="${PS4_HOST:-10.0.1.7}"
# shellcheck disable=SC2034
PORT="${PS4_FTP_PORT:-2121}"
# shellcheck disable=SC2034
ANDROID_HOST="${PS4_ANDROID_HOST:-10.0.1.6}"
KEY="$ROOT/tools/ssh/ps4_android_ed25519"
# shellcheck disable=SC2034
SSH_OPTS=(-i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new
	-o UserKnownHostsFile="$ROOT/tools/ssh/known_hosts" -o ConnectTimeout=8 -o ServerAliveInterval=15)
# Where the Android route mounts the Orbis user partition.
# shellcheck disable=SC2034
MNT=/data/local/tmp/ps4u
