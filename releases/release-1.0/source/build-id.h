/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b211-preflight-fix"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.21"
/* b211: fix false preflight fail — SFO advisory; /app0 opens without O_NOFOLLOW;
 * linux.elf CRC after asset open. Keep b210 safe-area wrap + boot CRC. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
