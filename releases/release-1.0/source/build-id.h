/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b225-l2-skip-page0-memset"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.35"
/* b225 / L2: skip page-0 EBDA memset alone. Restore Orbis-ident (b224 No).
 * Last clean L2 gate-prep cell before O1/R2; keep GDT/CR3/jump. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 1
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
