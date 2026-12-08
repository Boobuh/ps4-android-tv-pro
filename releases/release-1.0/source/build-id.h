/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b245-nofbcon"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.55"
/* b245 K4: b244 nomodeset still orbis-pre-jump-cleared / white LED 15s hard.
 * Sole new axis vs b243: strip console=tty0 + fbcon=* (no nomodeset).
 * Keep =m + 0002o warning-clean kernel + rw early HDD logs + G2 configure_vram.
 * Splash: pad Pro mark + inset scale so pill rim / letter o are not bottom-clipped. */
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
