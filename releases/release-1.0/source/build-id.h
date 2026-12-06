/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id, so
 * every report says which build it came from. Raise it for each public build. */
#define ATV_BUILD_ID "1.1-b200-qcell2-probe"
/* b200: last quiesce cell 2 (MSI only) + probe. b199 cell 6 No (pre-/init).
 * If this No → close loader quiesce matrix → early kernel/UART. */
#define ATV_B155_PROFILE_LADDER 0
