#include "boot-install-verify.h"
#include "boot-inputs.h"
#include "build-id.h"
#include "ps4-stat-abi.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef ROOT
#define ROOT "/user/app/ps4-android"
#endif

struct atv_boot_spec {
	const char *name;
	unsigned long long bytes;
	unsigned int crc32;
};

static const struct atv_boot_spec atv_boot_specs[] = {
	{"bzImage", ATV_KERNEL_BYTES, ATV_KERNEL_CRC32},
	{"bzImage-baikal", ATV_KERNEL_BAIKAL_BYTES, ATV_KERNEL_BAIKAL_CRC32},
	{"initramfs.cpio.xz", ATV_INITRD_BYTES, ATV_INITRD_CRC32},
	{"bootargs.txt", ATV_BOOTARGS_BYTES, ATV_BOOTARGS_CRC32},
	{"vram.txt", ATV_VRAM_BYTES, ATV_VRAM_CRC32},
};

static int path_stat_local(const char *path, struct stat *st)
{
	int fd = open(path, O_RDONLY | O_NOFOLLOW);
	if (fd < 0)
		return -1;
	int result = fstat(fd, st);
	int saved = errno;
	close(fd);
	errno = saved;
	return result;
}

int atv_boot_assets_verify(const char *boot_root, atv_boot_verify_log_fn log)
{
	char path[192], line[320];
	unsigned failures = 0;
	unsigned checked = (unsigned)(sizeof(atv_boot_specs) / sizeof(atv_boot_specs[0]));

	for (unsigned i = 0; i < checked; i++) {
		const struct atv_boot_spec *s = &atv_boot_specs[i];
		struct stat st;

		snprintf(path, sizeof(path), "%s/%s", boot_root, s->name);
		if (path_stat_local(path, &st)) {
			snprintf(line, sizeof(line), "Boot verify FAIL: missing %s\n", s->name);
			log(line);
			failures++;
			continue;
		}
		if (!S_ISREG(st.st_mode) || st.st_size <= 0) {
			snprintf(line, sizeof(line), "Boot verify FAIL: %s is not a regular file\n", s->name);
			log(line);
			failures++;
			continue;
		}
		if ((unsigned long long)st.st_size != s->bytes) {
			snprintf(line, sizeof(line),
				 "Boot verify FAIL: %s size=%lld expected=%llu pkg_crc32=0x%08x (reinstall PKG, open app once)\n",
				 s->name, (long long)st.st_size, s->bytes, s->crc32);
			log(line);
			failures++;
		} else {
			snprintf(line, sizeof(line), "Boot verify OK: %s %llu bytes pkg_crc32=0x%08x\n", s->name,
				 s->bytes, s->crc32);
			log(line);
		}
	}

	snprintf(line, sizeof(line), "Boot verify summary: %u checked, %u mismatch — PKG build %s\n", checked,
		 failures, ATV_BUILD_ID);
	log(line);
	return failures ? -1 : 0;
}

void atv_package_build_stamp_note(atv_boot_verify_log_fn log)
{
	char got[80] = {0}, line[256];
	char path[sizeof(ROOT) + 32];

	snprintf(path, sizeof(path), "%s/package-build-id", ROOT);
	int fd = open(path, O_RDONLY | O_NOFOLLOW);
	if (fd < 0) {
		snprintf(line, sizeof(line),
			 "Package stamp: missing %s (open app after PKG install to refresh boot/)\n", path);
		log(line);
		return;
	}
	ssize_t n = read(fd, got, sizeof(got) - 1);
	close(fd);
	if (n <= 0) {
		log("Package stamp: unreadable package-build-id\n");
		return;
	}
	got[n] = 0;
	while (n > 0 && (got[n - 1] == '\n' || got[n - 1] == '\r'))
		got[--n] = 0;
	if (strcmp(got, ATV_BUILD_ID)) {
		snprintf(line, sizeof(line),
			 "Package stamp MISMATCH: HDD=%s embedded_pkg=%s (install latest PKG)\n", got, ATV_BUILD_ID);
		log(line);
	} else {
		snprintf(line, sizeof(line), "Package stamp OK: %s\n", got);
		log(line);
	}
}