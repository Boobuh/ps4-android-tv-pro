/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b219-nomemenc"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.29"
/* b219: skip parse_mem_encrypt alone on kexec (stock minimal path). b175 bundled
 * that skip with other changes + an e820 wipe — never a clean A/B after b201+.
 * Keep b205 VGA-zero / b206 nosanitize / b208 norsdp. Quiesce matrix stays closed. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
