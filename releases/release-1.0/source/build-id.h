/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b214-root-io"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.24"
/* b214: atv_hdd_* elevates every HDD log create/write; post-root /app0 linux.elf
 * and stale boot CRC are advisory only (b213 aborted before install_boot refresh). */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
