/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b271-linux-pro-parity-mts"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.81"
/* b271 K1-o: port proven ps4-linux-pro Baikal stack into ATV R2 keep.
 * Bootargs = exact linux-pro line (acpi=noirq clocksource=tsc amdgpu.dpm=0;
 * NO drm.edid_firmware — blanks HDMI per NEVER-BREAK).
 * Kernel = 5.4.247-neocine-1.1-mts (LAN ps4_gbe). Nazky rescue + stock-parity
 * loader (IOMMU+VRAM+softreset) kept. */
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
