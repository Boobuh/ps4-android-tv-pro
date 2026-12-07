/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b207-bootpath"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.17"
/* b207: pre-load gate — refuse handoff if bzImage / bzImage-baikal / initrd are
 * missing or wrong size under /user/app/ps4-android/boot. Payload logs the
 * exact selected path to logs/boot-path-check.log; UI names the missing file. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
