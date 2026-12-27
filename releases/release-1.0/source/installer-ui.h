#ifndef PS4_INSTALLER_UI_H
#define PS4_INSTALLER_UI_H
#include <stdint.h>
int installer_ui_init(void);
void installer_ui_status(const char *message);
void installer_ui_progress(uint64_t written, uint64_t total);
/* Boot panel: one title line and one row (b307: no multi-line blocks on screen). */
void installer_ui_boot_status(const char *message, const char *detail);
void installer_ui_boot_refresh(void);
/* Startup stopped: show the message, stop the activity bar, wrap the detail. */
void installer_ui_boot_error(const char *message, const char *detail);
void installer_ui_failed(const char *detail);
int installer_ui_close(void);
#endif
