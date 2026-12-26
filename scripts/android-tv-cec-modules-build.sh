#!/usr/bin/env bash
# T1 (TV remote over HDMI-CEC): build CEC as *loadable modules* for the RUNNING
# K1 kernel — no new bzImage, no reboot risk (b277: MEDIA/CEC in the builtin
# config coincided with no HDMI). Output: build/cec-modules/{cec.ko,ps4-cec.ko}
#   cec.ko      CEC core + MEDIA_CEC_RC (TV remote keys -> input device)
#   ps4-cec.ko  linux-pro MN864729 driver (ICC i2c 0x3d), RX poll, soft-NACK TX
#               (never touches TX regs), patched with CEC_CAP_RC
# Load on the console (root SSH):  insmod cec.ko && insmod ps4-cec.ko
# Works because the running kernel has MODVERSIONS off, RC_CORE=y, RC_MAP=y.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LP="${ATV_LINUX_PRO_ROOT:-$(cd "$ROOT/.." && pwd)/ps4-linux-pro}"
KSRC="${ATV_NEOCINE_KSRC:-$LP/build/neocine-mts/kernel}"
CEC="${ATV_PS4_CEC_SRC:-$LP/vendor/ps4-mn864729-cec/driver}"
CFG="${ATV_RUNNING_CONFIG:-$ROOT/releases/release-1.0/kernel/baikal/config.k1-running-b281}"
OUT="$ROOT/build/cec-modules"
for n in "$KSRC/Makefile" "$CEC/ps4_cec.c" "$CFG"; do [[ -e "$n" ]] || { echo "missing $n" >&2; exit 1; }; done
mkdir -p "$OUT"; rm -f "$OUT"/*.ko
docker volume create atv-cec-kbuild >/dev/null
docker run -i --rm --platform=linux/amd64 \
	-v "$KSRC:/work/kernel:ro" -v "$CEC:/work/cecsrc:ro" -v "$CFG:/work/running.config:ro" \
	-v "$OUT:/work/out" -v atv-cec-kbuild:/work/kbuild ubuntu:24.04 bash -s <<'INNER'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive  # else debconf reads stdin and eats this heredoc
apt-get -qq update </dev/null >/dev/null
apt-get -qq install -y build-essential bc bison flex libssl-dev libelf-dev gcc-11 rsync kmod python3 </dev/null >/dev/null 2>&1
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110 >/dev/null
rsync -a --delete --exclude .git/ --exclude tools/testing/ /work/kernel/ /work/kbuild/
cd /work/kbuild
cp /work/running.config .config
# 5.4: CEC_CORE is a hidden tristate (only selected by drivers) -> give it a prompt
sed -i '/^config CEC_CORE$/{n;s/^\ttristate$/\ttristate "HDMI CEC core"/}' drivers/media/cec/Kconfig
grep -A1 '^config CEC_CORE$' drivers/media/cec/Kconfig
C=./scripts/config
$C --module MEDIA_SUPPORT --enable MEDIA_CEC_SUPPORT --module CEC_CORE --enable MEDIA_CEC_RC --disable DRM_DP_CEC
make olddefconfig >/dev/null
for k in CEC_CORE MEDIA_CEC_RC; do grep -E "^CONFIG_$k=" .config || { echo "MISSING $k"; exit 1; }; done
grep -q '^CONFIG_DRM_DP_CEC=y' .config && { echo "DRM_DP_CEC must stay off"; exit 1; }
grep -E '^CONFIG_LOCALVERSION=' .config
make -s modules_prepare
make -s M=drivers/media/cec modules KBUILD_MODPOST_WARN=1
mkdir -p /tmp/cecdrv && cp /work/cecsrc/ps4_cec.c /tmp/cecdrv/
python3 - /tmp/cecdrv/ps4_cec.c <<'PY'
import sys
p=sys.argv[1]; s=open(p).read(); a='caps = CEC_CAP_DEFAULTS;'
assert a in s
s=s.replace(a, a+'\n\tcaps |= CEC_CAP_RC; /* PS4 Android TV: TV remote keys -> input device */',1)
open(p,'w').write(s)
PY
echo 'obj-m += ps4-cec.o
ps4-cec-objs := ps4_cec.o' > /tmp/cecdrv/Kbuild
make -s M=/tmp/cecdrv modules KBUILD_MODPOST_WARN=1
cp drivers/media/cec/cec.ko /tmp/cecdrv/ps4-cec.ko /work/out/
for m in /work/out/*.ko; do echo "$(basename $m): $(modinfo -F vermagic $m)"; done
INNER
ls -la "$OUT"
