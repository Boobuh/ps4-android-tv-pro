/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b208-norsdp-hdd"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.18"
/* b208: b207 path gate OK; kexec OK; still pre-/init. b206 sanitize+VGA = No.
 * Isolate get_rsdp_addr skip on stock (not full b170). Append boot-path-check;
 * write pre-jump-summary.log to HDD. (handle_relocations-alone unsafe without
 * fixed load — left alone.) */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
