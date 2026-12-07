/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b218-stage9-clock"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.28"
/* b218: fix b217 unsigned now/auth wrap that closed VideoOut before stage 9 UI;
 * refresh clock after authorize; 3.5s payload pause; late stage9 HDD update.
 * Kernel path unchanged — still pre-/init until UART or new early-x86 evidence. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
