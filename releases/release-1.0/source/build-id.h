/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b215-stage9-ui"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.25"
/* b215: keep Orbis VideoOut through kexec stage 9 on HDMI + handoff-armed.log.
 * Linux amdgpu/tty0/edid cannot show text before /init — not the next lever. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
