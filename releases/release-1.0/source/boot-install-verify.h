#ifndef ATV_BOOT_INSTALL_VERIFY_H
#define ATV_BOOT_INSTALL_VERIFY_H
/* Compare installed boot/ files against sizes/CRC baked into boot-inputs.h (this PKG). */
typedef void (*atv_boot_verify_log_fn)(const char *line);
int atv_boot_assets_verify(const char *boot_root, atv_boot_verify_log_fn log);
void atv_package_build_stamp_note(atv_boot_verify_log_fn log);
/* Pre-load gate: both kernels + initrd must exist at boot_root with PKG sizes.
 * Writes logs/boot-path-check.log. Returns 0 ok, -1 missing/wrong. */
int atv_boot_path_preflight(const char *boot_root, atv_boot_verify_log_fn log);
/* Refuse USB/mnt paths; require ROOT under /user/. Returns 0 ok, -1 bad. */
int atv_hdd_only_paths_ok(atv_boot_verify_log_fn log);
/* Read /app0/sce_sys/param.sfo APP_VER and compare to ATV_APP_VER. 0 ok, -1 mismatch. */
int atv_sfo_app_ver_check(atv_boot_verify_log_fn log);
/* Size+CRC of package linux.elf under /app0/assets. 0 ok, -1 bad. */
int atv_package_linux_elf_check(atv_boot_verify_log_fn log);
/* Run light pre-root gates; returns 0 if every hard check passes. */
int atv_in_app_preflight(atv_boot_verify_log_fn log);
/* Buffer UI/check lines in memory until HDD flush (pre-root). */
void atv_preflight_capture_begin(atv_boot_verify_log_fn ui);
void atv_preflight_capture_line(const char *line);
atv_boot_verify_log_fn atv_preflight_capture_fn(void);
/* After elevation: write buffered + full re-check to logs/in-app-preflight.log
 * and logs/boot-verify-crc.log. Returns 0 ok, -1 hard fail (USB policy). */
int atv_in_app_checks_log_to_hdd(atv_boot_verify_log_fn ui);
#endif
