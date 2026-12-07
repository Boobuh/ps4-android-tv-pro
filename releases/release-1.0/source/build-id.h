/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b213-handoff-ui"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.23"
/* b213: Orbis observability — write pre-jump-summary + boot-screen under root;
 * show kexec CRC/layout on HDMI for 12s. No new kernel inject (0x666415c8). */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
