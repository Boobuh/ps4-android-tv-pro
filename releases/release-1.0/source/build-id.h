/* Written to logs/launcher.log and passed to Linux as androidtv.boot_id. */
#define ATV_BUILD_ID "1.1-b251-tsc-reliable"
/* Orbis Library tile version (param.sfo APP_VER/VERSION, max 8). Not ATV_BUILD_ID. */
#define ATV_APP_VER "01.61"
/* b251 K10: b250 maxcpus=1 still orbis-pre-jump-cleared / white LED 15s hard
 * (launcher verify OK bootargs 421 crc 0x222f4996 — maxcpus actually applied).
 * Sole new axis: tsc=reliable (rtyker Baikal cmdline parity).
 * Keep maxcpus=1 + tick accounting + NO_HZ_IDLE + PSI off + =m + G2. */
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
