/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b209-hdd-only"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.19"
/* b209: enforce HDD-only — skip removable USB disks when selecting p27;
 * strengthen verify/repack forbidden USB log-export strings; keep Orbis
 * ROOT=/user/app/ps4-android only. Kernel lever unchanged from b208. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
