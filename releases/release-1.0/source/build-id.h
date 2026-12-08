/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b238-r2-gpu-vram-ref"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.48"
/* b238: b237 O3 Yes — neocine /init + Arch mount; amdgpu GLADIUS probe fails
 * VRAM:0M / gmc_v7_0 -12 (CONFIG_MEMSIZE never written). Soft power-off in a
 * couple seconds. Enable reference GPU block under MINIMAL (configure_vram +
 * softreset); keep IOMMU/MSI off. New evidence supersedes b228/b229 ban. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
#define ATV_MINIMAL_GPU_VRAM 1
