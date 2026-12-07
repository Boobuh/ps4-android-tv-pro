/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b232-r2-skip-gpu-fw"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.42"
/* b232: drop IOMMU (b231 delayed power). Skip ATV Gladius FW cpio prepend —
 * neocine initramfs already carries edid; injected FW may hang HDMI path. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 1
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
