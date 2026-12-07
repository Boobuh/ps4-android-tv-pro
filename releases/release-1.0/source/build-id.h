/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b210-ui-checks"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.20"
/* b210: in-app preflight (HDD-only, SFO APP_VER, linux.elf, boot CRC) + safe-area
 * word wrap (space/path token breaks) so status text stays inside the HDMI frame. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
