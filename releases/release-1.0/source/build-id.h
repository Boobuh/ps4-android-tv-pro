/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b241-android-clean-args"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.51"
/* b241: b240 No — Orbis stage9 OK but bootstrap stayed orbis-pre-jump-cleared
 * (pre-/init) + 15s hard. b240 shipped Android 6.15.4 + Lineage initramfs with
 * leftover R2 bootargs (179B my_edid) and vram.txt=1024. Restore Android
 * bootargs (@60D / 1920x1080.bin) + vram=4096; keep G2 configure_vram-only. */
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
