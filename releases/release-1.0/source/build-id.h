/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b234-r2-wlanbt"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.44"
/* b234: b233 skip-gpu-freq → same white→blue@15–25s + 15s hard as b232 (L3 No).
 * Restore GPU freq (b227 soft baseline). Re-enable wlanbt(0x2) under MINIMAL
 * (was gated off; working linux-1024mb always resets BT/WiFi before jump). */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
