/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b226-r2-neocine-ref"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.36"
/* b226 / R2: known-good feeRnt 5.4 neocine bzImage + Nazky/rescue initramfs
 * through THIS kexec loader (not ps4-linux-loader). L2 closed (b223–b225 No).
 * Success: HDMI/tty0 or soft-recoverable Linux; failure keeps white-LED → loader. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
