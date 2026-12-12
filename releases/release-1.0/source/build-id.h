/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b263-k1j-amdgpu-aspm0"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.73"
/* b263 K1-j: b262 Orbis halt-only No — pre-/init like softreset. Ban ALL Orbis GPU
 * engine MMIO (halt+softreset). Restore pure G2 (b239/b255 /init path). Sole new
 * HDMI axis vs b255: amdgpu.aspm=0 (untried; not IRQ/dpm). Clean R2 args + vram1024. */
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
#define ATV_ORBIS_GPU_CLEAR 0
#define ATV_ORBIS_GPU_HALT 0
