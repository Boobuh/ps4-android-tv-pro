/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b258-k1f-sdma-halt"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.68"
/* b258 K1-f: back on b239-closest path. K1-e amdgpu.msi=0 Partial — /init Yes but
 * cik_ih sw_init -22 (worse than b255 sdma0 -110). Drop IRQ cmdline levers.
 * b239 G2 VRAM-only = only HDMI Yes; later identical assets hit sdma0 -110 —
 * SDMA engines likely dirty across soft reboots. Sole new axis: SDMA halt +
 * SDMA/GRBM softreset after configure_vram (fail0verflow subset; NOT full G1).
 * Clean R2 bootargs (no biosirq, no amdgpu.msi=0). */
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
#define ATV_MINIMAL_GPU_SDMA_RESET 1
