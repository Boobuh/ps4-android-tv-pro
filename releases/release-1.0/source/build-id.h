/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b253-k1a-neocine-probe"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.63"
/* b253 K1-a: b252 HZ_PERIODIC still orbis-pre-jump-cleared / white LED 15s hard
 * (stamp b252; launcher 5/5 CRC 0x47ff08c0; stage9/state2). Tick/cmdline micro-
 * toggles exhausted (K2–K11). Sole new axis: feeRnt 5.4 neocine bzImage + Android
 * probe init under G2 + vram 4096 + android-pro bootargs. Success =
 * bootstrap phase=k1a-neocine-probe + uname 5.4.247-neocine. */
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
