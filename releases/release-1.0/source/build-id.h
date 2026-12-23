/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b280-stock-gpu-reset"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.90"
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
#define ATV_MINIMAL_GPU_VRAM 1
#define ATV_MINIMAL_GPU_SOFTRESET 0
#define ATV_MINIMAL_GPU_SDMA_RESET 0
#define ATV_MINIMAL_STOCK_BAIKAL 1
#define ATV_ORBIS_GPU_CLEAR 0
#define ATV_ORBIS_GPU_HALT 0
