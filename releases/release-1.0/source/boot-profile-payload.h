#ifndef ATV_BOOT_PROFILE_PAYLOAD_H
#define ATV_BOOT_PROFILE_PAYLOAD_H
/* Freestanding helpers for the GoldHEN payload (no rodata pointer tables — PIE safe). */
#include "boot-profile-data.h"
#include "launch-protocol.h"

#define ATV_BOOT_PROFILE_LOGS "/user/app/ps4-android/logs/boot-profile.txt"
#define ATV_BOOT_PROFILE_BOOT ATV_BOOT_DIR "/boot-profile.txt"

static inline int atv_parse_vram_text(const char *buf, ssize_t got)
{
	int v = 0, i = 0;
	if (got <= 0)
		return 2048;
	while (i < got && (buf[i] == ' ' || buf[i] == '\t' || buf[i] == '\n' || buf[i] == '\r'))
		i++;
	for (; i < got && buf[i] >= '0' && buf[i] <= '9'; i++)
		v = v * 10 + (buf[i] - '0');
	if (v < 512 || v > 8192)
		return 2048;
	return v;
}

static inline int atv_vram_mb_from_file(void)
{
	char buf[32] = {0};
	int fd = open(ATV_BOOT_DIR "/vram.txt", O_RDONLY, 0);
	if (fd < 0)
		return 2048;
	ssize_t got = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	return atv_parse_vram_text(buf, got);
}

static inline int atv_boot_profile_read_from(const char *path)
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
	int p = atv_boot_profile_read_from(ATV_BOOT_PROFILE_LOGS);
	if (p >= 0)
		return p;
	p = atv_boot_profile_read_from(ATV_BOOT_PROFILE_BOOT);
	return p >= 0 ? p : 0;
}

static inline int atv_strlen_local(const char *s)
{
	int n = 0;
	while (s[n])
		n++;
	return n;
}

static inline void atv_copy_str(char *d, const char *s, size_t cap)
{
	size_t i = 0;
	for (; s[i] && i + 1 < cap; i++)
		d[i] = s[i];
	d[i] = 0;
}

static inline const char *atv_profile_embed_cmdline(int profile)
{
	switch (profile) {
	case 1:
		return ATV_CMDLINE_NEOCINE;
	case 2:
		return ATV_CMDLINE_MINIMAL;
	case 3:
		return ATV_CMDLINE_NEOCINE;
	case 4:
		return ATV_CMDLINE_ULTRA;
	case 5:
		return ATV_CMDLINE_DEFAULT_FILE;
	default:
		return 0;
	}
}

static inline int atv_read_bootargs_file(char *args, size_t cap)
{
	int fd = open(ATV_BOOT_DIR "/bootargs.txt", O_RDONLY, 0);
	if (fd < 0)
		return -104;
	ssize_t got = read(fd, args, cap - 1);
	close(fd);
	if (got <= 0)
		return -105;
	args[got] = 0;
	for (ssize_t i = 0; i < got; i++)
		if (args[i] == '\n' || args[i] == '\r')
			args[i] = 0;
	return 0;
}

static inline int atv_boot_profile_load_cmdline(int profile, char *args, size_t cap)
{
	if (profile < 0 || profile >= ATV_BOOT_PROFILE_COUNT)
		profile = 0;
	if (profile == 0) {
		int rc = atv_read_bootargs_file(args, cap);
		if (!rc)
			return 0;
		profile = 5;
	}
	const char *embed = atv_profile_embed_cmdline(profile);
	if (!embed)
		return -108;
	size_t len = (size_t)atv_strlen_local(embed);
	if (len + 1 > cap)
		return -108;
	atv_copy_str(args, embed, cap);
	return 0;
}

static inline int atv_boot_profile_fallback_cmdline(int failed_profile, char *args, size_t cap)
{
	int p = failed_profile + 1;
	if (p >= ATV_BOOT_PROFILE_COUNT)
		p = ATV_BOOT_PROFILE_COUNT - 1;
	return atv_boot_profile_load_cmdline(p, args, cap);
}

static inline void atv_profile_vram_triplet(int profile, int vram_file, int *a, int *b, int *c)
{
	switch (profile) {
	case 1:
		*a = 1024;
		*b = 4096;
		*c = 2048;
		return;
	case 2:
		*a = 4096;
		*b = 3072;
		*c = 2048;
		return;
	case 3:
		*a = 2048;
		*b = 4096;
		*c = 3072;
		return;
	case 4:
		*a = 3072;
		*b = 4096;
		*c = 2048;
		return;
	case 5:
		*a = 4096;
		*b = 2048;
		*c = 0;
		return;
	default:
		/* Profile 0: vram.txt is authoritative when present (b227).
		 * b226 R2 shipped vram.txt=1024 for linux-1024mb parity but this path
		 * forced 4096 first — kexec_load succeeded @4G so 1024 never ran. */
		if (vram_file > 0)
			*a = vram_file;
		else
			*a = 4096;
		*b = (*a != 4096) ? 4096 : 3072;
		*c = (*a != 2048 && *b != 2048) ? 2048 : 1024;
		if (*c == *a || *c == *b)
			*c = 0;
		return;
	}
}

static inline int atv_boot_profile_vram_list(int profile, int vram_file, int *out, int max_out)
{
	int a, b, c, n = 0;
	atv_profile_vram_triplet(profile, vram_file, &a, &b, &c);
	if (max_out > 0)
		out[n++] = a;
	if (n < max_out && b && b != a)
		out[n++] = b;
	if (n < max_out && c && c != a && c != b)
		out[n++] = c;
	return n;
}

#endif