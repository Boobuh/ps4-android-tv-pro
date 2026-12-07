#ifndef ATV_BOOT_PROFILE_LAUNCHER_H
#define ATV_BOOT_PROFILE_LAUNCHER_H
#include "boot-profile-data.h"
#include "build-id.h"
#include "atv-hdd-io.h"
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef ATV_APP_ROOT
#define ATV_APP_ROOT "/user/app/ps4-android"
#endif
#define ATV_BOOT_PROFILE_PRIMARY ATV_APP_ROOT "/logs/boot-profile.txt"
#define ATV_BOOT_PROFILE_MIRROR ATV_APP_ROOT "/boot/boot-profile.txt"

static inline int atv_boot_profile_write(int profile)
{
	char line[16];
	int n;
	if (profile < 0)
		profile = 0;
	if (profile >= ATV_BOOT_PROFILE_COUNT)
		profile = ATV_BOOT_PROFILE_COUNT - 1;
	n = snprintf(line, sizeof(line), "%d\n", profile);
	if (n <= 0)
		return -1;
	/* Always elevate via atv_hdd_write_file — never bare open(O_CREAT) on ROOT. */
	if (atv_hdd_write_file(ATV_BOOT_PROFILE_PRIMARY, line, (size_t)n))
		return -1;
	(void)atv_hdd_write_file(ATV_BOOT_PROFILE_MIRROR, line, (size_t)n);
	return 0;
}

static inline int atv_log_newer_than(const char *path, const struct stat *ref, int *have)
{
	struct stat st;
	*have = 0;
	if (stat(path, &st))
		return 0;
	*have = 1;
	return st.st_mtime >= ref->st_mtime;
}

static inline int atv_prev_launch_linux_silent(const char *root)
{
	char launcher[256], text[8192];
	struct stat last;
	snprintf(launcher, sizeof(launcher), "%s/logs/previous/launcher.log", root);
	int fd = open(launcher, O_RDONLY | O_NOFOLLOW);
	if (fd < 0)
		return 0;
	ssize_t n = read(fd, text, sizeof(text) - 1);
	int ok = fstat(fd, &last);
	close(fd);
	if (n <= 0 || !ok)
		return 0;
	text[n] = 0;
	if (!strstr(text, "authorizing the prepared Linux handoff"))
		return 0;
	char progress[256], bootstrap[256], kernel[256];
	snprintf(progress, sizeof(progress), "%s/logs/progress.log", root);
	snprintf(bootstrap, sizeof(bootstrap), "%s/logs/bootstrap.log", root);
	snprintf(kernel, sizeof(kernel), "%s/logs/kernel.log", root);
	int hp, hb, hk;
	if (atv_log_newer_than(progress, &last, &hp) && hp)
		return 0;
	if (atv_log_newer_than(bootstrap, &last, &hb) && hb)
		return 0;
	if (atv_log_newer_than(kernel, &last, &hk) && hk)
		return 0;
	return 1;
}

static inline int atv_prev_launch_linux_ok(const char *root)
{
	char launcher[256], text[8192];
	struct stat last;
	snprintf(launcher, sizeof(launcher), "%s/logs/previous/launcher.log", root);
	int fd = open(launcher, O_RDONLY | O_NOFOLLOW);
	if (fd < 0)
		return 0;
	ssize_t n = read(fd, text, sizeof(text) - 1);
	int ok = fstat(fd, &last);
	close(fd);
	if (n <= 0 || !ok)
		return 0;
	text[n] = 0;
	if (!strstr(text, "authorizing the prepared Linux handoff"))
		return 0;
	char progress[256], bootstrap[256];
	snprintf(progress, sizeof(progress), "%s/logs/progress.log", root);
	snprintf(bootstrap, sizeof(bootstrap), "%s/logs/bootstrap.log", root);
	int hp, hb;
	if (atv_log_newer_than(progress, &last, &hp) && hp)
		return 1;
	if (atv_log_newer_than(bootstrap, &last, &hb) && hb)
		return 1;
	return 0;
}

static inline int atv_boot_profile_read_path(const char *path)
{
	char buf[16] = {0};
	int fd = open(path, O_RDONLY, 0);
	if (fd < 0)
		return -1;
	ssize_t got = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	int p = 0, i = 0;
	while (i < got && (buf[i] == ' ' || buf[i] == '\t' || buf[i] == '\n' || buf[i] == '\r'))
		i++;
	for (; i < got && buf[i] >= '0' && buf[i] <= '9'; i++)
		p = p * 10 + (buf[i] - '0');
	if (p < 0 || p >= ATV_BOOT_PROFILE_COUNT)
		return -1;
	return p;
}

static inline int atv_boot_profile_read(void)
{
	int p = atv_boot_profile_read_path(ATV_BOOT_PROFILE_PRIMARY);
	if (p >= 0)
		return p;
	p = atv_boot_profile_read_path(ATV_BOOT_PROFILE_MIRROR);
	return p >= 0 ? p : 0;
}

/* Previous launch reached kexec handoff but Linux never produced HDD logs. */
static inline int atv_prev_launch_handoff_silent(const char *root)
{
	char launcher[256], text[8192];
	snprintf(launcher, sizeof(launcher), "%s/logs/previous/launcher.log", root);
	int fd = open(launcher, O_RDONLY | O_NOFOLLOW);
	if (fd < 0)
		return 0;
	ssize_t n = read(fd, text, sizeof(text) - 1);
	close(fd);
	if (n <= 0)
		return 0;
	text[n] = 0;
	if (!strstr(text, "authorizing the prepared Linux handoff"))
		return 0;
	if (strstr(text, "never wrote its logs"))
		return 1;
	return atv_prev_launch_linux_silent(root);
}

static inline int atv_boot_profile_sync_for_launch(const char *root)
{
	int cur = atv_boot_profile_read();
	if (atv_prev_launch_linux_ok(root)) {
		if (cur != 0)
			atv_boot_profile_write(0);
		return 0;
	}
#if ATV_B155_PROFILE_LADDER
	if (atv_prev_launch_handoff_silent(root)) {
		int next = (cur + 1) % ATV_BOOT_PROFILE_COUNT;
		if (next != cur) {
			atv_boot_profile_write(next);
			return next;
		}
	}
#else
	(void)atv_prev_launch_handoff_silent(root);
#endif
	return cur;
}

#endif