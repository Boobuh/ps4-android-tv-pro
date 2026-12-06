/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id, so
 * every report says which build it came from. Raise it for each public build. */
#define ATV_BUILD_ID "1.1-b199-qcell6-probe"
/* b199: quiesce cell 6 (MSI|GPU); keep probe initramfs; 20s soft-reboot.
 * b198 probe ruled out pre-/init with cell 4. Remaining matrix: 6 then 2. */
#define ATV_B155_PROFILE_LADDER 0
