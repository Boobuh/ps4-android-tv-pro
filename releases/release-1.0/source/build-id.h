/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b202-dense-scratch"
/* b202: b201 minimal path still pre-/init. Add ATV5/ATV6 decompress scratch
 * (UART ladder without wires). Soft power only — then read early-boot-scratch.log. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
