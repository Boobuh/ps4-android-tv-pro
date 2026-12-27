#!/usr/bin/env bash
# Build every kernel module the PS4 loads AFTER boot, for the frozen K1 kernel
# (5.4.247-neocine-1.1-mts-android, bzImage.b281-running). The one procedure.
# No new bzImage, no initramfs change: modules ship in the HDD overlay
# (releases/release-1.0/hdd-overlay/system/lib/modules/atv) or go over SSH.
#
#   cec.ko             CEC core (T1, TV remote over HDMI-CEC)
#   ps4-cec.ko         linux-pro MN864729 driver (ICC i2c 0x3d): RX poll,
#                      soft-NACK TX (tx_mode=0 never touches TX registers),
#                      + ps4-cec-async-done.patch (no completion under the
#                      CEC core lock: fixes the logical-address D-state hang)
#   atv_wifi_netns.ko  sets WIPHY_FLAG_NETNS_OK on the Marvell radio (T15) so
#                      it can move into Android's netns
#   atv_wifi_stainfo.ko adds TX_FAILED to client station info so Android's
#                      wificond accepts signal polls (signal bars, T15)
#   snd-aloop.ko       ALSA loopback card (K1 has CONFIG_SND_ALOOP unset): the
#                      DualSense speaker/mic bridge (T24) plays and records on it
#
# Works because the running kernel has MODVERSIONS off, MODULE_SIG_FORCE off,
# RC_CORE=y. Output: build/runtime-modules/*.ko (vermagic printed).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LP="${ATV_LINUX_PRO_ROOT:-$(cd "$ROOT/.." && pwd)/ps4-linux-pro}"
KSRC="${ATV_NEOCINE_KSRC:-$LP/build/neocine-mts/kernel}"
CEC="${ATV_PS4_CEC_SRC:-$LP/vendor/ps4-mn864729-cec/driver}"
CFG="${ATV_RUNNING_CONFIG:-$ROOT/releases/release-1.0/kernel/baikal/config.k1-running-b281}"
MODSRC="$ROOT/releases/release-1.0/kernel/modules"
OUT="$ROOT/build/runtime-modules"
for n in "$KSRC/Makefile" "$CEC/ps4_cec.c" "$CFG" "$MODSRC/atv_wifi_netns.c" "$MODSRC/atv_wifi_stainfo.c" "$MODSRC/ps4-cec-async-done.patch"; do
	[[ -e "$n" ]] || { echo "missing $n" >&2; exit 1; }
done
mkdir -p "$OUT"; rm -f "$OUT"/*.ko
docker volume create atv-cec-kbuild >/dev/null
docker run -i --rm --platform=linux/amd64 \
	-v "$KSRC:/work/kernel:ro" -v "$CEC:/work/cecsrc:ro" -v "$CFG:/work/running.config:ro" \
	-v "$MODSRC:/work/modsrc:ro" -v "$OUT:/work/out" -v atv-cec-kbuild:/work/kbuild \
	-e DEBIAN_FRONTEND=noninteractive ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive  # else debconf reads stdin and eats this heredoc
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y build-essential bc bison flex libssl-dev libelf-dev gcc-11 rsync kmod python3 </dev/null >/dev/null 2>&1
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110 >/dev/null
rsync -a --delete --exclude .git/ --exclude tools/testing/ /work/kernel/ /work/kbuild/
cd /work/kbuild
cp /work/running.config .config
# 5.4: CEC_CORE is a hidden tristate (only selected by drivers) -> give it a prompt
sed -i '/^config CEC_CORE$/{n;s/^\ttristate$/\ttristate "HDMI CEC core"/}' drivers/media/Kconfig
grep -A1 '^config CEC_CORE$' drivers/media/Kconfig | grep -q 'HDMI CEC core' || { echo 'CEC_CORE prompt patch failed'; exit 1; }
C=./scripts/config
# Keys go to a userspace follower (atv-cec-remote), not the RC layer.
$C --module MEDIA_SUPPORT --enable MEDIA_CEC_SUPPORT --module CEC_CORE --disable MEDIA_CEC_RC --disable DRM_DP_CEC
make olddefconfig >/dev/null
grep -E '^CONFIG_CEC_CORE=m' .config || { echo "MISSING CEC_CORE=m"; exit 1; }
grep -q '^CONFIG_DRM_DP_CEC=y' .config && { echo "DRM_DP_CEC must stay off"; exit 1; }
grep -E '^CONFIG_LOCALVERSION=' .config
make -s modules_prepare
make -s M=drivers/media/cec modules KBUILD_MODPOST_WARN=1
mkdir -p /tmp/cecdrv /tmp/wifi
cp /work/cecsrc/ps4_cec.c /tmp/cecdrv/
patch -d /tmp/cecdrv -p1 --forward < /work/modsrc/ps4-cec-async-done.patch
grep -A30 '^static int ps4_cec_adap_transmit' /tmp/cecdrv/ps4_cec.c | grep -qE 'cec_transmit_attempt_done\((adap|priv)' &&
	{ echo 'ps4-cec: adap_transmit still completes under the core lock'; exit 1; }
printf 'obj-m += ps4-cec.o\nps4-cec-objs := ps4_cec.o\n' > /tmp/cecdrv/Kbuild
make -s M=/tmp/cecdrv modules KBUILD_MODPOST_WARN=1
cp /work/modsrc/atv_wifi_netns.c /work/modsrc/atv_wifi_stainfo.c /tmp/wifi/
# stainfo needs net/wireless/core.h (struct cfg80211_registered_device) of this exact tree
printf 'obj-m += atv_wifi_netns.o atv_wifi_stainfo.o\nCFLAGS_atv_wifi_stainfo.o := -I$(srctree)/net/wireless\n' > /tmp/wifi/Kbuild
make -s M=/tmp/wifi modules KBUILD_MODPOST_WARN=1
# Upstream sound/drivers/aloop.c of this exact tree, out of tree (SND_PCM/SND_TIMER are built in).
mkdir -p /tmp/aloop
cp sound/drivers/aloop.c /tmp/aloop/
printf 'obj-m += snd-aloop.o\nsnd-aloop-objs := aloop.o\n' > /tmp/aloop/Kbuild
make -s M=/tmp/aloop modules KBUILD_MODPOST_WARN=1
cp drivers/media/cec/cec.ko /tmp/cecdrv/ps4-cec.ko /tmp/wifi/atv_wifi_netns.ko /tmp/wifi/atv_wifi_stainfo.ko /tmp/aloop/snd-aloop.ko /work/out/
for m in /work/out/*.ko; do echo "$(basename "$m"): $(modinfo -F vermagic "$m")"; done
INNER
ls -la "$OUT"
