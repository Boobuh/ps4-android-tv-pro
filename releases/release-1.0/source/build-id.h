/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b204-scratch-mirror"
/* b204: b203 still pre-/init; soft-power scratch was unknown_nonzero (NVS wipe
 * or hard power). Dual-write ATV0–ATV6 to NVS@0x7efe8000 + soft-RAM@0x7f000000
 * + meta slot — UART ladder proxy without wires. Soft power ONLY. Keep strip. */
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
