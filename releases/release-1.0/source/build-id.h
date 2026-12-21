/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b272-s0-calibrate-parity"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.82"
/* b272 S0: 6.15 Android + 0002r — skip Baikal EMC/WDT TSC calibration MMIO
 * (neocine 5.4 never touches it: ioremap fails early, "assuming default").
 * Loader = proven G2 (configure_vram only, no softreset) as b265/b266.
 * Cmdline = android-pro aligned to linux-pro contract (acpi=noirq, dpm=0,
 * no drm.edid_firmware; drop ruled-out maxcpus=1/tsc=reliable/preempt).
 * Init: HDD logs before amdgpu insmod. Compare vs b266. */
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
#define ATV_MINIMAL_STOCK_BAIKAL 0
#define ATV_ORBIS_GPU_CLEAR 0
#define ATV_ORBIS_GPU_HALT 0
