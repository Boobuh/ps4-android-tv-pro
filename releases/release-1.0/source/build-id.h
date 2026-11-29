/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id, so
 * every report says which build it came from. Raise it for each public build. */
#define ATV_BUILD_ID "1.1-b171-kexec-skip-decompress-console"
/* Profile ladder burned console cycles on the same early-kernel bug — hold profile 0. */
#define ATV_B155_PROFILE_LADDER 0
