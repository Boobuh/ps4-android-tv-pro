#ifndef ATV_LAUNCH_PROTOCOL_H
#define ATV_LAUNCH_PROTOCOL_H
/* Shared by the Orbis UI and the GoldHEN runner. No network discovery is used.
 * A fresh nonce prevents a previous run's report/release from advancing boot. */
#define ATV_LAUNCH_MAGIC 0x41545632U
#define ATV_LAUNCH_VERSION 4U
#ifndef ATV_CONTROL_PATH
#define ATV_CONTROL_PATH "/data/atv-launch-control.bin"
#endif
#ifndef ATV_RESULT_PATH
#define ATV_RESULT_PATH "/data/atv-payload-result.bin"
#endif
/* HDD-only: Orbis app, boot assets, and logs live on the internal user
 * partition. Never use USB mass-storage paths for install or diagnostics. */
#ifndef ATV_APP_ROOT
#define ATV_APP_ROOT "/user/app/ps4-android"
#endif
#ifndef ATV_BOOT_DIR
#define ATV_BOOT_DIR ATV_APP_ROOT "/boot"
#endif
#ifndef ATV_KEXEC_PREP_LOG
#define ATV_KEXEC_PREP_LOG ATV_APP_ROOT "/logs/kexec-prep.log"
#endif
#ifndef ATV_KEXEC_E820_LOG
#define ATV_KEXEC_E820_LOG ATV_APP_ROOT "/logs/kexec-e820.log"
#endif
#ifndef ATV_EARLY_SCRATCH_LOG
#define ATV_EARLY_SCRATCH_LOG ATV_APP_ROOT "/logs/early-boot-scratch.log"
#endif
/* The one launcher-side boot log (b310): every pre-jump line goes here through the
 * single emitter (atv-boot-log.h). It replaces the scattered per-topic *.log files. */
#ifndef ATV_LAUNCHER_LOG
#define ATV_LAUNCHER_LOG ATV_APP_ROOT "/logs/launcher.log"
#endif
struct atv_launch_control {
 unsigned int magic, version;
 unsigned long long nonce;
 unsigned int released, cancelled;
 unsigned int launcher_pid, reserved;
};
struct atv_launch_status {
 unsigned int magic;
 int stage, rc, cancel_rc;
 unsigned long long elapsed, nonce;
 /* Detected by the runner so the launcher can name an unsupported console. */
 unsigned short firmware, firmware_base;
 int southbridge;
};
_Static_assert(sizeof(struct atv_launch_control)==32,"launch control ABI");
_Static_assert(sizeof(struct atv_launch_status)==40,"launch status ABI");
static inline int atv_control_valid(const struct atv_launch_control *c,unsigned long long nonce){
 return c->magic==ATV_LAUNCH_MAGIC&&c->version==ATV_LAUNCH_VERSION&&c->nonce==nonce&&nonce!=0&&c->launcher_pid>1&&c->launcher_pid<0x7fffffffU;
}
static inline int atv_status_valid(const struct atv_launch_status *s,unsigned long long nonce){
 return s->magic==ATV_LAUNCH_MAGIC&&s->nonce==nonce&&nonce!=0&&s->stage>=1&&s->stage<=11;
}
/* Runner result codes the launcher explains to the user. */
#define ATV_RC_UNSUPPORTED_FIRMWARE (-120)
/* cancel_rc on status: display wait hit ATV_RC_DISPLAY_WAIT_TIMEOUT but ARM was forced. */
#define ATV_RC_FORCED_HANDOFF_DISPLAY (-113)
/* cancel_rc: final pre-ARM CRC mismatch ignored on Baikal (state still armed). */
#define ATV_RC_CRC_WARN_BAIKAL (-106)
/* Pre-ARM abort: kexec report v2 says staging layout invalid. */
#define ATV_RC_LAYOUT_INVALID (-121)
/* Pre-ARM abort: initrd physical address above kernel initrd_addr_max cap. */
#define ATV_RC_INITRD_ABOVE_MAX (-122)
/* Payload could not open/read the selected kernel under ATV_BOOT_DIR. */
#define ATV_RC_KERNEL_MISSING (-123)
/* Payload could not open/read initramfs.cpio.xz under ATV_BOOT_DIR. */
#define ATV_RC_INITRD_MISSING (-124)
/* Kernel/initrd opened but size != PKG expectation (boot-inputs.h). */
#define ATV_RC_BOOT_SIZE_MISMATCH (-125)
#ifndef ATV_BOOT_PATH_CHECK_LOG
#define ATV_BOOT_PATH_CHECK_LOG ATV_APP_ROOT "/logs/boot-path-check.log"
#endif
#ifndef ATV_PRE_JUMP_SUMMARY_LOG
#define ATV_PRE_JUMP_SUMMARY_LOG ATV_APP_ROOT "/logs/pre-jump-summary.log"
#endif
/* get_sb_id() >> 16: 1 Aeolia, 2 Belize, 3 Baikal, 4 Belize2. */
#define ATV_SB_FAMILY_BAIKAL 3
#endif
