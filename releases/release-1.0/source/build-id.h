/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b228-r2-baikal-gpu-vram"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.38"
/* b228: keep R2 neocine @1024; MINIMAL still skips IOMMU/MSI, but run
 * configure_vram + eeply GPU softreset (linux-1024mb parity). Justified by
 * b227 soft one-push reboot + blue/white LED (ICC alive, HDMI missing). */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
