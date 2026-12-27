/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b287-quota2"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.97"
/* b287: b286 with a 15-char build id (same length as b281's "1.1-b281-quota2").
 * b281 stamp rebuilt here = byte-identical eboot/payload (1,024,241 B); longer ids grew the
 * payload (+32 B) and b283-b286 all died pre-/init. Tests: id/payload length is the trigger.
 * b286: A/B — b281 kernel + b281 initramfs byte-exact (original androidtv-ps4.rc);
 * only eboot stamp differs from b281. b285 (rc +3 services) died pre-/init.
 * b285: A/B — b284 with the ORIGINAL b281 kernel (bzImage.b281-running). b283+b284
 * (my mwifiex kernel) both died pre-/init with no HDMI; b285 boots => my kernel is at fault.
 * b284: b283 minus ATV_WLANBT_RESET (b283: no HDMI/no network after jump — wlanbt
 * reset under MINIMAL suspected, as b234). Keeps mwifiex netns patch + rc services.
 * b283: b281 + loader wlanbt(0x2) reset under MINIMAL (ATV_WLANBT_RESET) so Linux
 * loads fresh 88W8897 FW and Bluetooth starts; rc: atv_sshd (root SSH :22),
 * atv_zram (1 GiB swap), atv_orient (phone apps upright, letterbox 1.01).
 * (b282 skipped: ambiguity with the quota2 build number.)
 * b281: b280 + xt_quota2 (+LOG) built into the 5.4 kernel (netd global alert;
 * b280 system_server died every ~5 s on bandwidthSetGlobalAlert), boot-complete
 * wait 900 s on first start / 420 s after, system_server crash-loop breaker. */
/* b280: b279 + loader stock-parity Baikal cleanup (ATV_MINIMAL_STOCK_BAIKAL 1):
 * IOMMU off + VRAM + GPU softreset, as the linux-1024mb loader that boots Arch
 * cleanly even after dirty ATV runs. Goal: no sdma0 -110 / no cold power needed.
 * b279: b278 kernel + crash-loop breaker in androidtv-ps4-start: a watched
 * service that really crashes (signal != 9 or exit != 0) 4x in 60 s gets its
 * crash evidence saved to crash-loop.log, then it and its onrestart chain are
 * ctl.stop-ped (b278: surfaceflinger SIGABRT cycled the framework 30x).
 * b278: b277 runtime + kernel rebuilt from the pinned b273 config + net set
 * only (b277 kconfig drifted: USB-net/MII off, MEDIA/CEC on -> no HDMI, no /init).
 * b277: K1-0 kernel rebuilt with DUMMY/MACVLAN/TUN + full netd netfilter
 * (NF_CONNTRACK/NF_NAT, xt matches/targets, raw/security tables, xfrm, tc).
 * b276 reached Android init launch; android-child.sh died on
 * `ip link add dummy0 type dummy` (no CONFIG_DUMMY). dummy0/macvlan now non-fatal.
 * b276: b275 + replace grep /dev/kmsg (never EOF — the real b274 hang after
 * the HDD .txt copy) with dmesg | grep.
 * b275: b274 + HDD log fix — DM_DISABLE_UDEV=1 (libdevmapper udev-cookie
 * wait hung cryptsetup after "Early logs"), timeouts on cryptsetup/mount,
 * no concurrent ps4-early-log loops. Same in androidtv-ps4-start.
 * b274: b273 kernel+initramfs with the exact b265 ATV cmdline (EDID back,
 * no acpi=noirq/clocksource/dpm0/noncq). b273 = self power-off, no logs.
 * b273 K1-0: neocine 5.4.247-neocine-1.1-mts-android (the kernel that reaches
 * /init + HDMI on this Pro: b237/b239/b265 + linux-pro Arch) + Android kconfig
 * (binder/binderfs, quota, cpusets, veth, iptables, SELinux, ION, squashfs).
 * Profile android-pro-54: linux-pro bootargs + runpm=0 + Android tokens, vram 1024.
 * Loader = G2 (configure_vram only) exactly as b265 (last full Yes).
 * Init: amdgpu builtin guard (no 6.15 insmod). b272 (6.15 + 0002r) = No. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
/* b283: reset Marvell WLAN/BT before jump even in MINIMAL (see linux_boot.c). */
#define ATV_WLANBT_RESET 0
#define ATV_MINIMAL_GPU_VRAM 1
#define ATV_MINIMAL_GPU_SOFTRESET 0
#define ATV_MINIMAL_GPU_SDMA_RESET 0
#define ATV_MINIMAL_STOCK_BAIKAL 1
#define ATV_ORBIS_GPU_CLEAR 0
#define ATV_ORBIS_GPU_HALT 0
