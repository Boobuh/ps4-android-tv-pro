#ifndef ATV_BOOT_INSTALL_VERIFY_H
#define ATV_BOOT_INSTALL_VERIFY_H
/* Compare installed boot/ files against sizes baked into boot-inputs.h (this PKG). */
typedef void (*atv_boot_verify_log_fn)(const char *line);
int atv_boot_assets_verify(const char *boot_root, atv_boot_verify_log_fn log);
void atv_package_build_stamp_note(atv_boot_verify_log_fn log);
#endif