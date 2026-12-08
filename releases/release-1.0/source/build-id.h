/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b246-preempt-vol"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.56"
/* b246 K5: b245 nofbcon still orbis-pre-jump-cleared / white LED 15s hard.
 * Sole new axis: preempt=voluntary (PREEMPT_DYNAMIC; neocine-like scheduler).
 * Keep =m + 0002o warning-clean kernel + G2 configure_vram; no tty0/fbcon/nomodeset.
 * Splash: softer AA cut + thicken Pro bottom rim + larger lockup inset. */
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
