/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b254-k1b-r2-cmdline-probe"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.64"
/* b254 K1-b: b253 K1-a (neocine+probe+android-pro args/vram4096) still
 * orbis-pre-jump-cleared (launcher 5/5 CRC neocine 0xffffffff / probe 0x0d4de28a).
 * Sole new axis: R2 keep bootargs + vram=1024 (working b239 env) with same
 * neocine + Android probe. Success=phase=k1a-neocine-probe + uname 5.4. */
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
