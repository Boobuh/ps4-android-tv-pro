/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b233-r2-skip-gpu-freq"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.43"
/* b233: b232 skip-FW → white then blue@15-25s (kernel alive) but 15s hard hold;
 * neocine cpio only has liverpool_* FW — restore Gladius prepend. Skip Orbis
 * set_gpu_freq/pstate/vddnp (new axis). No Baikal MMIO. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 1
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
