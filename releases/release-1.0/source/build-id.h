/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b262-k1i-orbis-gpu-halt"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.72"
/* b262 K1-i: b261 Orbis GPU clear+softreset No — pre-/init (orbis-pre-jump-cleared),
 * long white + blue/white 1–2s + 15s hard. Softreset banned in Orbis too (G1/K1-f class).
 * Next sole axis vs b239/b255: Orbis halt-only (no 0x8020/0xe60). Quiesce=G2. Clean R2. */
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
#define ATV_ORBIS_GPU_HALT 1
