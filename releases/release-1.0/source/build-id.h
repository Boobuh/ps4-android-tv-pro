/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b255-k1c-r2-full-keep"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.65"
/* b255 K1-c: b254 K1-b (neocine+Android probe+R2 args/vram1024) launcher 5/5,
 * stage9 OK, still orbis-pre-jump-cleared. User: mostly BLUE LED blink every
 * 3–5s (b227-class Partial — ICC/kernel more alive than white 15s hard).
 * Sole new axis vs K1-b: restore full R2 keep initrd (Nazky Arch rescue) —
 * control that b239 path still reaches /init. Success=phase=r2-pre-switch-root. */
#define ATV_L1_PREJUMP_DRY_RUN 0
#define ATV_L2_SKIP_MTRR 0
#define ATV_L2_SKIP_ORBIS_IDENT 0
#define ATV_L2_SKIP_PAGE0_MEMSET 0
#define ATV_SKIP_GPU_FW 0
#define ATV_SKIP_GPU_FREQ 0
#define ATV_B155_PROFILE_LADDER 0
#define ATV_MINIMAL_BOOT 1
#define ATV_MINIMAL_GPU_VRAM 1
#define ATV_MINIMAL_GPU_SOFTRESET 0
