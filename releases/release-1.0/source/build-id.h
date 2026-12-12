/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b259-k1g-amdgpu-dpm0"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.69"
/* b259 K1-g: b258 SDMA halt/reset No — orbis-pre-jump-cleared (G1-class hang).
 * Anchor remains b239: G2 configure_vram only + clean R2 bootargs → HDMI Yes.
 * Restore SDMA_RESET=0 (pure G2). Sole new axis: amdgpu.dpm=0 (PS4 Linux classic;
 * no kexec GPU MMIO beyond VRAM). Prefer hard-unplug before install if GPU dirty. */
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
