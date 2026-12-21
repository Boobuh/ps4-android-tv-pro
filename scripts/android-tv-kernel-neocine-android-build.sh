#!/usr/bin/env bash
# K1-0: build 5.4.247-neocine-1.1-mts-android = the proven ps4-linux-pro Baikal Pro
# kernel (feeRnt v5.4.247__neocine-1.1 + ps4_gbe) plus the kconfig the Android TV
# runtime needs (binder/binderfs, quota, cpusets, veth, iptables, SELinux, ION).
#
# Inputs (read-only, from the sibling ps4-linux-pro checkout by default):
#   ATV_NEOCINE_KSRC    kernel tree          (default ../ps4-linux-pro/build/neocine-mts/kernel)
#   ATV_NEOCINE_CONFIG  proven base .config  (default ../ps4-linux-pro/downloads/ps4-linux-baikal/config-neocine-1.1-mts)
#   ATV_NEOCINE_MTS     ps4_gbe driver tree  (default ../ps4-linux-pro/vendor/ps4-mts-linux-driver)
#   ATV_NEOCINE_FW      EXTRA_FIRMWARE dir   (default ../ps4-linux-pro/tmp/ps4-extra-firmware)
# Output: build/neocine-android/out/{bzImage,config,System.map,modules/}
#
# Not an Android release by itself: pair with ATV_BOOT_PROFILE=android-pro-54
# (releases/release-1.0/kernel/baikal/boot-profile.android-pro-54.json).
# See docs/BAIKAL-PRO-ANDROID-ROADMAP.md, Phase 2 (K1-0).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LP="${ATV_LINUX_PRO_ROOT:-$(cd "$ROOT/.." && pwd)/ps4-linux-pro}"
KSRC="${ATV_NEOCINE_KSRC:-$LP/build/neocine-mts/kernel}"
BASECFG="${ATV_NEOCINE_CONFIG:-$LP/downloads/ps4-linux-baikal/config-neocine-1.1-mts}"
MTS="${ATV_NEOCINE_MTS:-$LP/vendor/ps4-mts-linux-driver}"
FW="${ATV_NEOCINE_FW:-$LP/tmp/ps4-extra-firmware}"
OUT="$ROOT/build/neocine-android/out"
LOCALVERSION="-neocine-1.1-mts-android"
IMG="${ATV_NEOCINE_IMAGE:-ubuntu:24.04}"
VOL="${ATV_NEOCINE_VOLUME:-atv-neocine-android-kbuild}"

for need in "$KSRC/Makefile" "$BASECFG" "$MTS/driver/ps4_gbe.c"; do
	[[ -e "$need" ]] || { echo "ERROR: missing $need" >&2; exit 1; }
done
[[ -d "$FW" ]] || { echo "ERROR: missing firmware dir $FW" >&2; exit 1; }
mkdir -p "$OUT"

docker rm -f atv-neocine-android-build >/dev/null 2>&1 || true
docker volume create "$VOL" >/dev/null
# Kernel source bind is read-only; compile on a named volume (virtiofs drops .o
# files under parallel make on bind-mounted Mac paths — linux-pro lesson).
# -i is required: the build script arrives on stdin (heredoc). Without it the
# container's `bash -s` reads nothing and exits 0 (first K1-0 run, 2026-12-21).
docker run -i --rm --name atv-neocine-android-build --platform=linux/amd64 \
	--memory="${ATV_NEOCINE_MEM:-6g}" --memory-swap="${ATV_NEOCINE_SWAP:-8g}" --cpus="${ATV_NEOCINE_CPUS:-4}" \
	-v "$KSRC:/work/kernel:ro" \
	-v "$BASECFG:/work/base.config:ro" \
	-v "$MTS:/work/mts:ro" \
	-v "$FW:/work/firmware:ro" \
	-v "$OUT:/work/out:rw" \
	-v "$VOL:/work/kbuild" \
	-e DEBIAN_FRONTEND=noninteractive \
	-e "JOBS=${ATV_NEOCINE_JOBS:-4}" \
	-e "ATV_LV=$LOCALVERSION" \
	-e "FAST=${ATV_NEOCINE_FAST:-0}" \
	"$IMG" bash -s <<'INNER'
set -euo pipefail
export PATH=/usr/lib/ccache:$PATH
# Suffix lives only in CONFIG_LOCALVERSION: an env LOCALVERSION would be appended
# again by make (first K1-0 build: ...-mts-android-neocine-1.1-mts-android).
LV="$ATV_LV"
apt-get update -qq
apt-get install -y -qq build-essential bc bison flex libssl-dev libelf-dev \
	gcc-11 g++-11 ccache xz-utils rsync python3 kmod >/tmp/apt.log 2>&1 || { tail -40 /tmp/apt.log; exit 1; }
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110
update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-11 110
update-alternatives --install /usr/bin/cc cc /usr/bin/gcc-11 110

rsync -a --delete --exclude '.git/' --exclude 'tools/testing/' /work/kernel/ /work/kbuild/
cd /work/kbuild
if [[ "$FAST" != 1 || ! -f .config ]]; then
	make mrproper >/dev/null 2>&1 || true
	cp /work/base.config .config
fi

# Same bpcie glue + SATA phy + ps4_gbe wiring as ps4-linux-pro neocine-mts.
for P in /work/mts/patches/5.4.247-bpcie-glue-read32-and-gbe-wiring.patch \
	/work/mts/patches/5.4.247-baikal-sata-phy-trace-length.patch; do
	[[ -f "$P" ]] || continue
	if patch -p1 --forward --dry-run <"$P" >/dev/null 2>&1; then
		patch -p1 --forward <"$P" >/dev/null
		echo "APPLIED $(basename "$P")"
	else
		echo "SKIP $(basename "$P") (already applied / n.a.)"
	fi
done
mkdir -p drivers/net/ethernet/sony
cp -f /work/mts/driver/ps4_gbe.c /work/mts/driver/Kconfig /work/mts/driver/Makefile drivers/net/ethernet/sony/
grep -q "ethernet/sony/Kconfig" drivers/net/ethernet/Kconfig ||
	sed -i '/source "drivers\/net\/ethernet\/smsc\/Kconfig"/a source "drivers/net/ethernet/sony/Kconfig"' drivers/net/ethernet/Kconfig
grep -q "CONFIG_NET_VENDOR_SONY" drivers/net/ethernet/Makefile ||
	sed -i '/obj-$(CONFIG_NET_VENDOR_SMSC)/a obj-$(CONFIG_NET_VENDOR_SONY) += sony/' drivers/net/ethernet/Makefile

C=./scripts/config
$C --enable NET_VENDOR_SONY --enable PS4_GBE
# --- Android runtime requirements (docs/BAIKAL-PRO-ANDROID-ROADMAP.md F2) ---
$C --enable STAGING --enable ANDROID --enable ANDROID_BINDER_IPC --enable ANDROID_BINDERFS \
	--set-str ANDROID_BINDER_DEVICES "binder,hwbinder,vndbinder" \
	--enable ASHMEM --enable ION --enable ION_SYSTEM_HEAP --enable MEMFD_CREATE
$C --enable QUOTA --enable QUOTACTL --enable QFMT_V2 --enable QUOTA_NETLINK_INTERFACE
$C --enable CPUSETS --enable PROC_PID_CPUSET --enable CGROUP_FREEZER --enable MEMCG
$C --enable VETH --enable NETFILTER_ADVANCED --enable IP_NF_IPTABLES --enable IP_NF_FILTER \
	--enable IP_NF_MANGLE --enable IP_NF_NAT --enable IP_NF_TARGET_MASQUERADE \
	--enable IP6_NF_IPTABLES --enable IP6_NF_FILTER --enable IP6_NF_MANGLE \
	--enable NETFILTER_XT_MATCH_OWNER --enable NETFILTER_XT_TARGET_IDLETIMER \
	--enable NETFILTER_XT_MATCH_QUOTA --enable NETFILTER_XT_MATCH_BPF --enable NETFILTER_XT_MATCH_STATISTIC
$C --enable BPF_SYSCALL --enable CGROUP_BPF --enable BPF_JIT
$C --enable AUDIT --enable SECURITY --enable SECURITY_NETWORK --enable SECURITYFS \
	--enable SECURITY_SELINUX --set-val SECURITY_SELINUX_CHECKREQPROT_VALUE 0 \
	--set-str LSM "selinux,yama,loadpin,safesetid,integrity"
$C --enable FUSE_FS --enable OVERLAY_FS --enable SQUASHFS --enable SQUASHFS_XZ \
	--enable UHID --enable INPUT_UINPUT --enable HIDRAW --enable SYNC_FILE --enable SW_SYNC \
	--enable IKCONFIG --enable IKCONFIG_PROC --enable NETCONSOLE --enable NETCONSOLE_DYNAMIC
# Keep the proven display path: amdgpu builtin (neocine), DC on.
$C --enable DRM_AMDGPU --enable DRM_AMD_DC
$C --set-str LOCALVERSION "$LV" --disable LOCALVERSION_AUTO
# EXTRA_FIRMWARE: keep only blobs that exist in the mounted dir.
$C --set-str EXTRA_FIRMWARE_DIR /work/firmware
cur=$(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"/\1/p' .config)
keep=""
for f in $cur; do [[ -f "/work/firmware/$f" ]] && keep="${keep}${keep:+ }$f" || echo "  drop missing firmware: $f"; done
$C --set-str EXTRA_FIRMWARE "$keep"

make olddefconfig
missing=0
for k in ANDROID_BINDER_IPC ANDROID_BINDERFS QUOTA QFMT_V2 CPUSETS VETH IP_NF_IPTABLES IP6_NF_IPTABLES \
	NETFILTER_XT_MATCH_OWNER SECURITY_SELINUX ION PS4_GBE DRM_AMDGPU MEMFD_CREATE SQUASHFS_XZ; do
	if grep -q "^CONFIG_${k}=[ym]" .config; then echo "OK   CONFIG_$k"; else echo "MISS CONFIG_$k"; missing=1; fi
done
[[ "$missing" == 0 ]] || { echo "ERROR: Android kconfig missing after olddefconfig"; exit 1; }

echo "=== make bzImage modules (gcc $(gcc -dumpversion), -j$JOBS) ==="
make -j"$JOBS" bzImage 2>&1 | tail -5
make -j"$JOBS" modules 2>&1 | tail -3
rm -rf /work/out/modules
make INSTALL_MOD_PATH=/work/out/modules modules_install >/dev/null
cp -f arch/x86/boot/bzImage /work/out/bzImage
cp -f .config /work/out/config
cp -f System.map /work/out/System.map
cp -f Module.symvers /work/out/Module.symvers 2>/dev/null || true
grep -aq "5.4.247${LV}" /work/out/bzImage || { echo "ERROR: bzImage lacks version marker"; exit 1; }
echo "BUILT $(stat -c%s /work/out/bzImage) bytes 5.4.247${LV}"
INNER

[[ -s "$OUT/bzImage" && -s "$OUT/config" ]] || { echo "ERROR: no bzImage/config in $OUT (container did not build)" >&2; exit 1; }
ls -la "$OUT/bzImage" "$OUT/config"
echo "Next (K1-b′): copy $OUT/bzImage → build/android-tv-assets/bzImage-baikal, then"
echo "  ATV_BOOT_PROFILE=android-pro-54 bash scripts/android-tv-build-live.sh release"
