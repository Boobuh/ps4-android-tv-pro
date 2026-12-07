#ifndef ATV_HDD_IO_H
#define ATV_HDD_IO_H
#include <stddef.h>
/*
 * HDD I/O under /user/app/ps4-android MUST go through these helpers.
 * They always elevate via ps4_as_root() for mkdir/create/write/rename.
 * Safe to call from already-elevated code (nested jailbreak is OK).
 *
 * Do NOT plain open(O_CREAT) / mkdir / rename on ROOT paths after the
 * launcher drops privileges — that silently fails (b208 pre-jump bug).
 *
 * Note: do not include sys/types.h here — Orbis mode_t ABI requires
 * ps4-stat-abi.h first in translation units that use struct stat.
 */
#ifndef ATV_APP_ROOT
#define ATV_APP_ROOT "/user/app/ps4-android"
#endif

int atv_hdd_ensure_logs_dir(void);
/* Atomic write: path.next → fsync → rename to path. Returns 0 ok, -1 fail. */
int atv_hdd_write_file(const char *path, const void *data, size_t len);
/* Same but appends a trailing newline if body does not already end with one. */
int atv_hdd_write_text(const char *path, const char *text);
/* mkdir(path, mode); ignores EEXIST. mode is octal bits (e.g. 0755). */
int atv_hdd_mkdir(const char *path, unsigned mode);

#endif
