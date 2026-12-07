/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b203-bootlog-strip"
/* b203: keep b202 dense ATV5/ATV6 scratch + probe. Orbis path strips to boot
 * sync + HDMI countdown + HDD logs only (no Android asset refresh). Soft power
 * after white LED → reopen → early-boot-scratch.log / on-screen decode. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
