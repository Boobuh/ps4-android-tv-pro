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
	-v "$ROOT/releases/release-1.0/kernel/baikal/xt_quota2:/work/quota2:ro" \
	-v "$OUT:/work/out:rw" \
	-v "$VOL:/work/kbuild" \
	-e DEBIAN_FRONTEND=noninteractive \
	-e "JOBS=${ATV_NEOCINE_JOBS:-4}" \
	-e "ATV_LV=$LOCALVERSION" \
	-e "FAST=${ATV_NEOCINE_FAST:-0}" \
	-e "PIN=${ATV_NEOCINE_PIN:-0}" \
	"$IMG" bash -s <<'INNER'
set -euo pipefail
export PATH=/usr/lib/ccache:$PATH
# Suffix lives only in CONFIG_LOCALVERSION: an env LOCALVERSION would be appended
# again by make (first K1-0 build: ...-mts-android-neocine-1.1-mts-android).
LV="$ATV_LV"
apt-get update -qq
apt-get install -y -qq build-essential bc bison flex libssl-dev libelf-dev \
	gcc-11 g++-11 ccache xz-utils rsync python3 kmod git >/tmp/apt.log 2>&1 || { tail -40 /tmp/apt.log; exit 1; }
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110
update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-11 110
update-alternatives --install /usr/bin/cc cc /usr/bin/gcc-11 110

rsync -a --delete --exclude '.git/' --exclude 'tools/testing/' --exclude 'certs/signing_key.pem' --exclude 'certs/signing_key.x509' /work/kernel/ /work/kbuild/
# b277: the source tree lives on case-insensitive APFS, so of each case pair
# (xt_TCPMSS.c / xt_tcpmss.c, xt_MARK.h / xt_mark.h, ipt_ECN.h …) only one file
# survives. Restore every colliding path from git into the case-sensitive volume.
if [[ -d /work/kernel/.git ]]; then
	G=(git -c safe.directory='*' --git-dir=/work/kernel/.git)
	n=0
	while IFS= read -r p; do
		mkdir -p "/work/kbuild/$(dirname "$p")"
		"${G[@]}" show "HEAD:$p" >"/work/kbuild/$p" && n=$((n + 1))
	done < <("${G[@]}" ls-files | awk '{l=tolower($0); c[l]++; p[l]=p[l] "\n" $0} END {for (k in c) if (c[k] > 1) print substr(p[k], 2)}')
	echo "case-collision files restored from git: $n"
	[[ -f net/netfilter/xt_TCPMSS.c || -f /work/kbuild/net/netfilter/xt_TCPMSS.c ]] || { echo "ERROR: xt_TCPMSS.c still missing"; exit 1; }
fi
cd /work/kbuild
if [[ "$FAST" != 1 || ! -f .config ]]; then
	make mrproper >/dev/null 2>&1 || true
	cp /work/base.config .config
elif [[ "$PIN" == 1 ]]; then
	# b281: FAST reused a stale b277 .config from the volume (MEDIA/CEC on,
	# USB-net off). A pinned build always starts from the pinned base.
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

# b281: Android netd needs the quota2 match (bandwidthSetGlobalAlert) and its
# NFLOG alert socket. On b280 netd failed the global alert and system_server
# died with it every ~5 s. 5.4 port of the AOSP source + namespace patch, builtin.
# b283: Marvell 88W8897 (mwifiex) — allow moving the radio into Android's netns
# (iw phy set netns failed EOPNOTSUPP -> no Wi-Fi in Android) and stop enabling
# power-save by default (linux-pro: FW hangs in PS -> card reset -> BT dies).
python3 - drivers/net/wireless/marvell/mwifiex/cfg80211.c <<'MWIFIEX'
import sys
p = sys.argv[1]; s = open(p).read()
a = 'WIPHY_FLAG_PS_ON_BY_DEFAULT;'
if 'WIPHY_FLAG_NETNS_OK' not in s:
    assert s.count(a) == 1, 'mwifiex PS flag anchor missing'
    s = s.replace(a, 'WIPHY_FLAG_NETNS_OK; /* PS4 ATV: Android netns, PS off by default */', 1)
    open(p, 'w').write(s)
print('mwifiex: NETNS_OK set, PS_ON_BY_DEFAULT dropped')
MWIFIEX
grep -q 'WIPHY_FLAG_NETNS_OK' drivers/net/wireless/marvell/mwifiex/cfg80211.c || { echo "ERROR: mwifiex patch failed"; exit 1; }
cp -f /work/quota2/xt_quota2.c net/netfilter/xt_quota2.c
cp -f /work/quota2/xt_quota2.h include/linux/netfilter/xt_quota2.h
grep -q 'config NETFILTER_XT_MATCH_QUOTA2$' net/netfilter/Kconfig || python3 - net/netfilter/Kconfig <<'KCFG'
import sys
p = sys.argv[1]; s = open(p).read()
entry = """config NETFILTER_XT_MATCH_QUOTA2
	tristate '"quota2" match support'
	depends on NETFILTER_ADVANCED
	help
	  Named byte-counter match used by Android netd (from AOSP common kernel).

config NETFILTER_XT_MATCH_QUOTA2_LOG
	bool '"quota2" Netfilter LOG support'
	depends on NETFILTER_XT_MATCH_QUOTA2
	default n
	help
	  Log once via NETLINK_NFLOG when a quota2 limit is passed (netd alerts).

"""
a = 'config NETFILTER_XT_MATCH_RATEEST\n'
assert a in s, 'Kconfig anchor missing'
open(p, 'w').write(s.replace(a, entry + a, 1))
KCFG
grep -q 'xt_quota2.o' net/netfilter/Makefile ||
	sed -i '/obj-$(CONFIG_NETFILTER_XT_MATCH_QUOTA) += xt_quota.o/a obj-$(CONFIG_NETFILTER_XT_MATCH_QUOTA2) += xt_quota2.o' net/netfilter/Makefile
grep -q 'xt_quota2.o' net/netfilter/Makefile || { echo "ERROR: quota2 Makefile wiring failed"; exit 1; }

C=./scripts/config
$C --enable NETFILTER_XT_MATCH_QUOTA2 --enable NETFILTER_XT_MATCH_QUOTA2_LOG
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
# --- b277: link types + full netd netfilter set ---
# b276 console: android-child.sh `ip link add dummy0 type dummy` -> "Unknown
# device type" (no CONFIG_DUMMY) killed Android init under set -eu; eth0 hand-off
# needs MACVLAN. IP_NF_NAT/MASQUERADE above were silently dropped by
# olddefconfig because NF_CONNTRACK/NF_NAT were never enabled. Set follows the
# 6.15 Android config (releases/release-1.0/kernel/config) / android-base.
$C --enable DUMMY --enable MACVLAN --enable MACVTAP --enable TUN --enable BRIDGE --enable VLAN_8021Q
$C --enable NETFILTER --enable NETFILTER_NETLINK --enable NETFILTER_NETLINK_QUEUE \
	--enable NETFILTER_NETLINK_LOG --enable NETFILTER_NETLINK_ACCT \
	--enable NF_CONNTRACK --enable NF_CONNTRACK_MARK --enable NF_CONNTRACK_SECMARK \
	--enable NF_CONNTRACK_EVENTS --enable NF_CONNTRACK_PROCFS --enable NF_CT_NETLINK \
	--enable NF_CT_PROTO_DCCP --enable NF_CT_PROTO_SCTP --enable NF_CT_PROTO_UDPLITE \
	--enable NF_CONNTRACK_FTP --enable NF_CONNTRACK_TFTP --enable NF_CONNTRACK_IRC \
	--enable NF_CONNTRACK_PPTP --enable NF_CONNTRACK_SANE --enable NF_CONNTRACK_H323 \
	--enable NF_CONNTRACK_AMANDA --enable NF_CONNTRACK_NETBIOS_NS \
	--enable NF_NAT --enable NF_NAT_MASQUERADE --enable NF_NAT_REDIRECT \
	--enable NF_DEFRAG_IPV4 --enable NF_DEFRAG_IPV6 \
	--enable NETFILTER_XTABLES --enable NETFILTER_XT_MARK --enable NETFILTER_XT_CONNMARK \
	--enable NETFILTER_XT_NAT --enable NETFILTER_TPROXY \
	--enable NF_SOCKET_IPV4 --enable NF_SOCKET_IPV6 --enable NF_TPROXY_IPV4 --enable NF_TPROXY_IPV6
for m in COMMENT CONNLIMIT CONNMARK CONNTRACK HASHLIMIT HELPER IPRANGE LENGTH LIMIT MAC MARK \
	PKTTYPE POLICY SOCKET STATE STRING TIME U32 ADDRTYPE MULTIPORT; do
	$C --enable "NETFILTER_XT_MATCH_$m"
done
for t in CLASSIFY CONNMARK CONNSECMARK CT MARK NFLOG NFQUEUE SECMARK TCPMSS TPROXY TRACE \
	REDIRECT MASQUERADE NETMAP NOTRACK CHECKSUM; do
	$C --enable "NETFILTER_XT_TARGET_$t"
done
$C --enable IP_NF_RAW --enable IP_NF_SECURITY --enable IP_NF_TARGET_REJECT \
	--enable IP_NF_TARGET_REDIRECT --enable IP_NF_TARGET_NETMAP \
	--enable IP_NF_MATCH_AH --enable IP_NF_MATCH_ECN --enable IP_NF_MATCH_TTL --enable IP_NF_MATCH_RPFILTER \
	--enable IP_NF_ARPTABLES --enable IP_NF_ARPFILTER --enable IP_NF_ARP_MANGLE \
	--enable IP6_NF_RAW --enable IP6_NF_NAT --enable IP6_NF_TARGET_MASQUERADE \
	--enable IP6_NF_TARGET_REJECT --enable IP6_NF_MATCH_RPFILTER
$C --enable IP_ADVANCED_ROUTER --enable IP_MULTIPLE_TABLES --enable IPV6_MULTIPLE_TABLES \
	--enable IPV6_ROUTER_PREF --enable IPV6_ROUTE_INFO --enable IPV6_OPTIMISTIC_DAD --enable IPV6_MIP6 \
	--enable INET_DIAG --enable INET_DIAG_DESTROY --enable INET_RAW_DIAG --enable PACKET --enable UNIX \
	--enable XFRM_USER --enable XFRM_STATISTICS --enable XFRM_MIGRATE --enable XFRM_INTERFACE \
	--enable INET_ESP --enable INET6_ESP --enable INET6_IPCOMP --enable NET_KEY
$C --enable NET_SCHED --enable NET_SCH_HTB --enable NET_SCH_INGRESS --enable NET_SCH_TBF \
	--enable NET_CLS_ACT --enable NET_CLS_U32 --enable NET_CLS_BPF --enable NET_CLS_MATCHALL \
	--enable NET_ACT_BPF --enable NET_ACT_POLICE --enable NET_EMATCH --enable NET_EMATCH_U32
$C --enable CGROUP_PIDS --enable CGROUP_SCHED --enable CGROUP_CPUACCT --enable SECCOMP --enable SECCOMP_FILTER
# DS4 on 5.4 = hid-sony (hid-playstation is 5.12+) — deferred: b278 keeps the change net-only.
[[ "$PIN" == 1 ]] || $C --enable HID_SONY --enable SONY_FF
# Keep the proven display path: amdgpu builtin (neocine), DC on.
$C --enable DRM_AMDGPU --enable DRM_AMD_DC
$C --set-str LOCALVERSION "$LV" --disable LOCALVERSION_AUTO
# EXTRA_FIRMWARE: keep only blobs that exist in the mounted dir.
$C --set-str EXTRA_FIRMWARE_DIR /work/firmware
cur=$(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"/\1/p' /work/base.config)  # b277: base, not .config (FAST reuse kept an emptied list)
keep=""
for f in $cur; do [[ -f "/work/firmware/$f" ]] && keep="${keep}${keep:+ }$f" || echo "  drop missing firmware: $f"; done
$C --set-str EXTRA_FIRMWARE "$keep"
[[ -n "$keep" ]] || { echo "ERROR: EXTRA_FIRMWARE empty (Marvell Wi-Fi/BT blobs would be lost)"; exit 1; }; echo "EXTRA_FIRMWARE: $keep"

make olddefconfig
# b278: pinned-base gate. b277 booted to no HDMI after its config drifted beyond
# the net set (MEDIA/CEC on, USB-net + MII off). With PIN=1 (base = the proven
# b273 config), no base symbol may change, and only network/cgroup/HID symbols
# may be added.
if [[ "$PIN" == 1 ]]; then
	python3 - /work/base.config .config <<'GATE'
import re, sys
def load(p):
    d = {}
    for l in open(p):
        m = re.match(r'^CONFIG_(\w+)=(.*)', l)
        if m: d[m.group(1)] = m.group(2)
    return d
base, new = load(sys.argv[1]), load(sys.argv[2])
ignore = {'EXTRA_FIRMWARE', 'EXTRA_FIRMWARE_DIR', 'LOCALVERSION', 'CC_VERSION_TEXT', 'GCC_VERSION', 'CLANG_VERSION', 'LD_VERSION', 'AS_VERSION'}
allow = re.compile(r'NET|NF_|NFT_|XT_|IP_|IP6|IPV6|INET|XFRM|VLAN|MACV|^TAP$|^TUN$|DUMMY|BRIDGE|^LLC$|^STP$|GARP|MRP|FIB_RULES|GRO_CELLS|DST_CACHE|CGROUP|SECCOMP|HID_SONY|SONY_FF|CONNTRACK|ESP|^NET_KEY$|XFRM|SCH_|CLS_|ACT_|EMATCH|TEXTSEARCH|CRYPTO_(ECHAINIV|SEQIV|AUTHENC|GCM|GHASH|CTR|CCM|CBC|HMAC|SHA|MD5|DES|AEAD|NULL|GF128MUL|LIB_)|AH|IPCOMP|TUNNEL|IPIP|SIT|GRE|L2TP')
deny = re.compile(r'MEDIA|CEC|DRM|USB|SND|FB|AMD|HDMI|VIDEO|BACKLIGHT|ACPI|PCI|SATA|ATA_|SCSI|PS4|BAIKAL|MII$|INPUT|HID_(?!SONY)')
bad = []
for k, v in base.items():
    if k in ignore: continue
    if new.get(k) != v: bad.append(f'CHANGED/REMOVED {k}: {v} -> {new.get(k)}')
for k, v in new.items():
    if k in base or k in ignore: continue
    if deny.search(k) or not allow.search(k): bad.append(f'UNEXPECTED ADD {k}={v}')
added = [k for k in new if k not in base and k not in ignore]
print(f'pin gate: base={len(base)} new={len(new)} added={len(added)} violations={len(bad)}')
if bad:
    print('\n'.join(bad[:80])); sys.exit(1)
GATE
	[[ $? == 0 ]] || { echo "ERROR: pinned-config gate failed (see above)"; exit 1; }
fi
missing=0
for k in ANDROID_BINDER_IPC ANDROID_BINDERFS QUOTA QFMT_V2 CPUSETS VETH IP_NF_IPTABLES IP6_NF_IPTABLES \
	NETFILTER_XT_MATCH_OWNER SECURITY_SELINUX ION PS4_GBE DRM_AMDGPU MEMFD_CREATE SQUASHFS_XZ \
	DUMMY MACVLAN TUN NF_CONNTRACK NF_NAT IP_NF_NAT IP_NF_TARGET_MASQUERADE IP_NF_RAW IP6_NF_RAW \
	NETFILTER_XT_MATCH_CONNTRACK NETFILTER_XT_MATCH_STATE NETFILTER_XT_TARGET_MARK \
	NETFILTER_XT_TARGET_CONNMARK NETFILTER_XT_TARGET_NFLOG IP_NF_TARGET_REJECT \
	XFRM_USER NET_SCH_INGRESS NET_CLS_U32 CGROUP_PIDS SECCOMP_FILTER \
	NETFILTER_XT_MATCH_QUOTA2 NETFILTER_XT_MATCH_QUOTA2_LOG; do
	if grep -q "^CONFIG_${k}=[ym]" .config; then echo "OK   CONFIG_$k"; else echo "MISS CONFIG_$k"; missing=1; fi
done
[[ "$missing" == 0 ]] || { echo "ERROR: Android kconfig missing after olddefconfig"; exit 1; }

echo "=== make bzImage modules (gcc $(gcc -dumpversion), -j$JOBS) ==="
make -j"$JOBS" bzImage >/tmp/make-bz.log 2>&1 || { grep -E -B2 -A2 "error|Error [0-9]|No rule" /tmp/make-bz.log | head -60; exit 1; }; tail -3 /tmp/make-bz.log
make -j"$JOBS" modules 2>&1 | tail -3
rm -rf /work/out/modules 2>/dev/null || echo "  (old /work/out/modules not removable on the Mac bind mount; overwriting)"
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
