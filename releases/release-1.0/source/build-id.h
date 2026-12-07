/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b205-vga0-sfo"
/* b205: b204 dual scratch wiped after soft power — DRAM scratch telemetry ruled
 * out (only HDD survives). VGA-zero alone on stock decompress (keep console_init
 * for tty0/HDMI). Fix PKG APP_VER/TITLE (was hardcoded 01.14). Keep boot strip. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
