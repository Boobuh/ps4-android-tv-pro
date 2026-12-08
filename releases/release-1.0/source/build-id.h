/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b235-r2-bootargs-ref"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.45"
/* b235: b234 wlanbt → same white→blue@15–25s + 15s hard (L4 No). Restore
 * MINIMAL skip-wlanbt (b227 soft). C1: drop ATV-only clocksource=tsc reboot=b
 * (REF parity minus earlyprintk — bare earlyprintk still banned by b188 guard). */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
