/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b206-nosan-sfo"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.16"
/* b206: b205 VGA-zero alone No (kexec OK, no bootstrap). Soft-power scratch still
 * dead. Isolate sanitize_boot_params skip on stock decompress (b170 bundled it
 * with VGA/RSDP/relocs). Keep console_init for tty0/HDMI. SFO 01.16 + TITLE
 * includes APP_VER so Library cannot stay stuck on 01.14 visually. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
