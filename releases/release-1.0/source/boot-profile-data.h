#ifndef ATV_BOOT_PROFILE_DATA_H
#define ATV_BOOT_PROFILE_DATA_H

#define ATV_BOOT_PROFILE_COUNT 6
#define ATV_BOOT_PROFILE_TAG " androidtv.boot_profile="

/* b188: do not touch Baikal UART MMIO before southbridge (white-LED hang). Re-add only with physical UART after /init. */
#define ATV_CMDLINE_UART ""

/* Same cmdline family as downloads/ps4-linux-baikal/bootargs.txt (neocine / PS4 Linux internal). */
#define ATV_CMDLINE_NEOCINE \
	"panic=0 pci=nocrs intremap=off iommu=off console=null consoleblank=0 clocksource=tsc " \
	"net.ifnames=0 rdinit=/init enforcing=0 video=HDMI-A-1:1920x1080@60D " \
	"drm.edid_firmware=edid/1920x1080.bin fbcon=nodefer loglevel=7 ignore_loglevel" \
	ATV_CMDLINE_UART " androidtv.hdmi_failsafe=45"

#define ATV_CMDLINE_MINIMAL \
	"pci=nocrs intremap=off iommu=off panic=20 rdinit=/init enforcing=0 " \
	"console=null loglevel=7 nomodeset modprobe.blacklist=amdgpu" ATV_CMDLINE_UART

#define ATV_CMDLINE_ULTRA \
	"panic=20 rdinit=/init enforcing=0 console=null loglevel=7 pci=nocrs iommu=off" \
	ATV_CMDLINE_UART

#define ATV_CMDLINE_DIAG \
	"pci=nocrs intremap=off iommu=off nomodeset amdgpu.modeset=0 modprobe.blacklist=amdgpu " \
	"panic=20 rdinit=/init enforcing=0 console=null " \
	"loglevel=7 ignore_loglevel" ATV_CMDLINE_UART

#define ATV_CMDLINE_DEFAULT_FILE ATV_CMDLINE_DIAG

struct atv_boot_profile_row {
	int vram_mb;
	int vram_alt1;
	int vram_alt2;
	const char *cmdline;
	const char *label;
};

static const struct atv_boot_profile_row atv_boot_profiles[ATV_BOOT_PROFILE_COUNT] = {
	{0, 4096, 2048, NULL, "package bootargs.txt + vram.txt"},
	{4096, 2048, 3072, ATV_CMDLINE_NEOCINE, "neocine-like cmdline, 4G VRAM"},
	{4096, 3072, 2048, ATV_CMDLINE_MINIMAL, "minimal cmdline, 4G VRAM"},
	{2048, 4096, 3072, ATV_CMDLINE_NEOCINE, "neocine cmdline, 2G VRAM (Slim map)"},
	{3072, 4096, 2048, ATV_CMDLINE_ULTRA, "ultra-short cmdline, 3G VRAM"},
	{4096, 2048, 0, ATV_CMDLINE_DEFAULT_FILE, "diag cmdline embedded, 4G VRAM"},
};

#endif