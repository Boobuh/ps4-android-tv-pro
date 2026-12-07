/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b217-preauth-log"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.27"
/* b217: handoff-armed + HDMI snapshot BEFORE authorize; payload pause after stage 9.
 * b215: authorize-first raced — kexec-prep stage 9 existed, no handoff-armed.log.
 * Also ships PRO library icon/splash; SFO skip without WARN noise. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
