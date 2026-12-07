#include "ps4-stat-abi.h"
#include "boot-install-verify.h"
#include "boot-inputs.h"
#include "build-id.h"
#include "atv-hdd-io.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef ROOT
#define ROOT "/user/app/ps4-android"
#endif
#ifndef ASSET_ROOT
#define ASSET_ROOT "/app0/assets"
#endif
#ifndef SFO_PATH
#define SFO_PATH "/app0/sce_sys/param.sfo"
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

/* IEEE CRC-32 matching Python zlib.crc32 / boot-inputs.h. */
static const unsigned int atv_crc_tab[256] = {
	0x00000000U, 0x77073096U, 0xee0e612cU, 0x990951baU, 0x076dc419U, 0x706af48fU, 0xe963a535U, 0x9e6495a3U,
	0x0edb8832U, 0x79dcb8a4U, 0xe0d5e91eU, 0x97d2d988U, 0x09b64c2bU, 0x7eb17cbdU, 0xe7b82d07U, 0x90bf1d91U,
	0x1db71064U, 0x6ab020f2U, 0xf3b97148U, 0x84be41deU, 0x1adad47dU, 0x6ddde4ebU, 0xf4d4b551U, 0x83d385c7U,
	0x136c9856U, 0x646ba8c0U, 0xfd62f97aU, 0x8a65c9ecU, 0x14015c4fU, 0x63066cd9U, 0xfa0f3d63U, 0x8d080df5U,
	0x3b6e20c8U, 0x4c69105eU, 0xd56041e4U, 0xa2677172U, 0x3c03e4d1U, 0x4b04d447U, 0xd20d85fdU, 0xa50ab56bU,
	0x35b5a8faU, 0x42b2986cU, 0xdbbbc9d6U, 0xacbcf940U, 0x32d86ce3U, 0x45df5c75U, 0xdcd60dcfU, 0xabd13d59U,
	0x26d930acU, 0x51de003aU, 0xc8d75180U, 0xbfd06116U, 0x21b4f4b5U, 0x56b3c423U, 0xcfba9599U, 0xb8bda50fU,
	0x2802b89eU, 0x5f058808U, 0xc60cd9b2U, 0xb10be924U, 0x2f6f7c87U, 0x58684c11U, 0xc1611dabU, 0xb6662d3dU,
	0x76dc4190U, 0x01db7106U, 0x98d220bcU, 0xefd5102aU, 0x71b18589U, 0x06b6b51fU, 0x9fbfe4a5U, 0xe8b8d433U,
	0x7807c9a2U, 0x0f00f934U, 0x9609a88eU, 0xe10e9818U, 0x7f6a0dbbU, 0x086d3d2dU, 0x91646c97U, 0xe6635c01U,
	0x6b6b51f4U, 0x1c6c6162U, 0x856530d8U, 0xf262004eU, 0x6c0695edU, 0x1b01a57bU, 0x8208f4c1U, 0xf50fc457U,
	0x65b0d9c6U, 0x12b7e950U, 0x8bbeb8eaU, 0xfcb9887cU, 0x62dd1ddfU, 0x15da2d49U, 0x8cd37cf3U, 0xfbd44c65U,
	0x4db26158U, 0x3ab551ceU, 0xa3bc0074U, 0xd4bb30e2U, 0x4adfa541U, 0x3dd895d7U, 0xa4d1c46dU, 0xd3d6f4fbU,
	0x4369e96aU, 0x346ed9fcU, 0xad678846U, 0xda60b8d0U, 0x44042d73U, 0x33031de5U, 0xaa0a4c5fU, 0xdd0d7cc9U,
	0x5005713cU, 0x270241aaU, 0xbe0b1010U, 0xc90c2086U, 0x5768b525U, 0x206f85b3U, 0xb966d409U, 0xce61e49fU,
	0x5edef90eU, 0x29d9c998U, 0xb0d09822U, 0xc7d7a8b4U, 0x59b33d17U, 0x2eb40d81U, 0xb7bd5c3bU, 0xc0ba6cadU,
	0xedb88320U, 0x9abfb3b6U, 0x03b6e20cU, 0x74b1d29aU, 0xead54739U, 0x9dd277afU, 0x04db2615U, 0x73dc1683U,
	0xe3630b12U, 0x94643b84U, 0x0d6d6a3eU, 0x7a6a5aa8U, 0xe40ecf0bU, 0x9309ff9dU, 0x0a00ae27U, 0x7d079eb1U,
	0xf00f9344U, 0x8708a3d2U, 0x1e01f268U, 0x6906c2feU, 0xf762575dU, 0x806567cbU, 0x196c3671U, 0x6e6b06e7U,
	0xfed41b76U, 0x89d32be0U, 0x10da7a5aU, 0x67dd4accU, 0xf9b9df6fU, 0x8ebeeff9U, 0x17b7be43U, 0x60b08ed5U,
	0xd6d6a3e8U, 0xa1d1937eU, 0x38d8c2c4U, 0x4fdff252U, 0xd1bb67f1U, 0xa6bc5767U, 0x3fb506ddU, 0x48b2364bU,
	0xd80d2bdaU, 0xaf0a1b4cU, 0x36034af6U, 0x41047a60U, 0xdf60efc3U, 0xa867df55U, 0x316e8eefU, 0x4669be79U,
	0xcb61b38cU, 0xbc66831aU, 0x256fd2a0U, 0x5268e236U, 0xcc0c7795U, 0xbb0b4703U, 0x220216b9U, 0x5505262fU,
	0xc5ba3bbeU, 0xb2bd0b28U, 0x2bb45a92U, 0x5cb36a04U, 0xc2d7ffa7U, 0xb5d0cf31U, 0x2cd99e8bU, 0x5bdeae1dU,
	0x9b64c2b0U, 0xec63f226U, 0x756aa39cU, 0x026d930aU, 0x9c0906a9U, 0xeb0e363fU, 0x72076785U, 0x05005713U,
	0x95bf4a82U, 0xe2b87a14U, 0x7bb12baeU, 0x0cb61b38U, 0x92d28e9bU, 0xe5d5be0dU, 0x7cdcefb7U, 0x0bdbdf21U,
	0x86d3d2d4U, 0xf1d4e242U, 0x68ddb3f8U, 0x1fda836eU, 0x81be16cdU, 0xf6b9265bU, 0x6fb077e1U, 0x18b74777U,
	0x88085ae6U, 0xff0f6a70U, 0x66063bcaU, 0x11010b5cU, 0x8f659effU, 0xf862ae69U, 0x616bffd3U, 0x166ccf45U,
	0xa00ae278U, 0xd70dd2eeU, 0x4e048354U, 0x3903b3c2U, 0xa7672661U, 0xd06016f7U, 0x4969474dU, 0x3e6e77dbU,
	0xaed16a4aU, 0xd9d65adcU, 0x40df0b66U, 0x37d83bf0U, 0xa9bcae53U, 0xdebb9ec5U, 0x47b2cf7fU, 0x30b5ffe9U,
	0xbdbdf21cU, 0xcabac28aU, 0x53b39330U, 0x24b4a3a6U, 0xbad03605U, 0xcdd70693U, 0x54de5729U, 0x23d967bfU,
	0xb3667a2eU, 0xc4614ab8U, 0x5d681b02U, 0x2a6f2b94U, 0xb40bbe37U, 0xc30c8ea1U, 0x5a05df1bU, 0x2d02ef8dU
};

static unsigned int crc32_update(unsigned int crc, const unsigned char *buf, size_t n)
{
	crc = ~crc;
	for (size_t i = 0; i < n; i++)
		crc = atv_crc_tab[(crc ^ buf[i]) & 0xffU] ^ (crc >> 8);
	return ~crc;
}

static int path_stat_flags(const char *path, struct stat *st, int flags)
{
	int fd = open(path, O_RDONLY | flags);
	if (fd < 0)
		return -1;
	int result = fstat(fd, st);
	int saved = errno;
	close(fd);
	errno = saved;
	return result;
}

static int path_stat_local(const char *path, struct stat *st)
{
	/* HDD install tree: do not follow symlinks. */
	return path_stat_flags(path, st, O_NOFOLLOW);
}

static int path_stat_pkg(const char *path, struct stat *st)
{
	/* /app0 package files: match launcher open() (no O_NOFOLLOW). Some Orbis
	 * sandboxes return EPERM/EACCES on O_NOFOLLOW for sce_sys/assets. */
	return path_stat_flags(path, st, 0);
}

static int file_crc32_flags(const char *path, unsigned int *out_crc, int flags)
{
	unsigned char buf[65536];
	unsigned int crc = 0;
	int fd = open(path, O_RDONLY | flags);
	if (fd < 0)
		return -1;
	for (;;) {
		ssize_t n = read(fd, buf, sizeof(buf));
		if (n < 0) {
			int saved = errno;
			close(fd);
			errno = saved;
			return -1;
		}
		if (n == 0)
			break;
		crc = crc32_update(crc, buf, (size_t)n);
	}
	close(fd);
	*out_crc = crc;
	return 0;
}

static int file_crc32(const char *path, unsigned int *out_crc)
{
	return file_crc32_flags(path, out_crc, O_NOFOLLOW);
}

static int path_looks_like_usb(const char *path)
{
	if (!path)
		return 1;
	if (strstr(path, "/mnt/usb") || strstr(path, "/mnt/usb0") || strstr(path, "/mnt/usb1"))
		return 1;
	if (strstr(path, "/usb/") || strstr(path, "/USB") || strstr(path, "/media/usb"))
		return 1;
	return 0;
}

int atv_hdd_only_paths_ok(atv_boot_verify_log_fn log)
{
	static const char *paths[] = {
		ROOT,
		ROOT "/boot",
		ROOT "/logs",
		ASSET_ROOT,
		SFO_PATH,
	};
	unsigned failures = 0;

	if (strncmp(ROOT, "/user/", 6) != 0) {
		log("HDD-only FAIL: ROOT must be under /user/ (internal HDD)\n");
		failures++;
	}
	for (unsigned i = 0; i < sizeof(paths) / sizeof(paths[0]); i++) {
		if (path_looks_like_usb(paths[i])) {
			char line[256];
			snprintf(line, sizeof(line), "HDD-only FAIL: USB path refused: %s\n", paths[i]);
			log(line);
			failures++;
		}
	}
	if (!failures)
		log("HDD-only OK: ROOT=/user/app/ps4-android (no USB storage paths)\n");
	return failures ? -1 : 0;
}

int atv_sfo_app_ver_check(atv_boot_verify_log_fn log)
{
	unsigned char buf[8192];
	char line[256];
	/* Must already run under ps4_as_root (boot_install_verify_note / preflight). */
	int fd = open(SFO_PATH, O_RDONLY);
	if (fd < 0) {
		/* Not a boot blocker — /app0 may be remounted; avoid WARN noise in launcher.log. */
		snprintf(line, sizeof(line), "SFO check skip: %s errno=%d (Library APP_VER still in TITLE)\n", SFO_PATH,
			 errno);
		log(line);
		return 0;
	}
	ssize_t n = read(fd, buf, sizeof(buf));
	close(fd);
	if (n < 20) {
		log("SFO check skip: param.sfo too short (continuing)\n");
		return 0;
	}
	/* Minimal PSF parse: index table → key/data offsets for Utf8 APP_VER. */
	unsigned magic = (unsigned)buf[0] | ((unsigned)buf[1] << 8) | ((unsigned)buf[2] << 16) | ((unsigned)buf[3] << 24);
	if (magic != 0x46535000U) {
		log("SFO check skip: bad PSF magic (continuing)\n");
		return 0;
	}
	unsigned key_off = (unsigned)buf[8] | ((unsigned)buf[9] << 8) | ((unsigned)buf[10] << 16) | ((unsigned)buf[11] << 24);
	unsigned data_off = (unsigned)buf[12] | ((unsigned)buf[13] << 8) | ((unsigned)buf[14] << 16) | ((unsigned)buf[15] << 24);
	unsigned count = (unsigned)buf[16] | ((unsigned)buf[17] << 8) | ((unsigned)buf[18] << 16) | ((unsigned)buf[19] << 24);
	char got[16] = {0};
	int found = 0;
	for (unsigned i = 0; i < count; i++) {
		unsigned base = 20 + i * 16;
		if (base + 16 > (unsigned)n)
			break;
		unsigned krel = (unsigned)buf[base] | ((unsigned)buf[base + 1] << 8);
		unsigned dlen = (unsigned)buf[base + 4] | ((unsigned)buf[base + 5] << 8) |
				((unsigned)buf[base + 6] << 16) | ((unsigned)buf[base + 7] << 24);
		unsigned drel = (unsigned)buf[base + 12] | ((unsigned)buf[base + 13] << 8) |
				((unsigned)buf[base + 14] << 16) | ((unsigned)buf[base + 15] << 24);
		unsigned kpos = key_off + krel;
		unsigned dpos = data_off + drel;
		if (kpos >= (unsigned)n || dpos >= (unsigned)n)
			continue;
		const char *key = (const char *)(buf + kpos);
		if (strcmp(key, "APP_VER") != 0)
			continue;
		size_t avail = dlen;
		if (avail > sizeof(got) - 1)
			avail = sizeof(got) - 1;
		if (dpos + avail > (unsigned)n)
			avail = (size_t)n - dpos;
		memcpy(got, buf + dpos, avail);
		got[avail] = 0;
		/* Trim at first NUL / control / trailing spaces. */
		for (size_t j = 0; j < sizeof(got); j++) {
			if (got[j] == 0)
				break;
			if ((unsigned char)got[j] <= 32) {
				got[j] = 0;
				break;
			}
		}
		found = 1;
		break;
	}
	if (!found) {
		log("SFO check skip: APP_VER key missing (continuing)\n");
		return 0;
	}
	if (strcmp(got, ATV_APP_VER) != 0) {
		snprintf(line, sizeof(line),
			 "SFO check note: param.sfo APP_VER=%s embedded=%s (reinstall PKG if Library tile is stale)\n",
			 got, ATV_APP_VER);
		log(line);
		return 0; /* advisory */
	}
	snprintf(line, sizeof(line), "SFO check OK: APP_VER=%s matches embedded\n", got);
	log(line);
	return 0;
}

int atv_package_linux_elf_check(atv_boot_verify_log_fn log)
{
	char path[192], line[320];
	struct stat st;
	unsigned int crc = 0;

	snprintf(path, sizeof(path), "%s/linux.elf", ASSET_ROOT);
	if (path_stat_pkg(path, &st)) {
		snprintf(line, sizeof(line), "Package check FAIL: missing %s (errno %d)\n", path, errno);
		log(line);
		return -1;
	}
	if (!S_ISREG(st.st_mode) || st.st_size <= 0) {
		log("Package check FAIL: linux.elf is not a regular file\n");
		return -1;
	}
#ifdef ATV_LINUX_ELF_BYTES
	if ((unsigned long long)st.st_size != ATV_LINUX_ELF_BYTES) {
		snprintf(line, sizeof(line),
			 "Package check FAIL: linux.elf size=%lld expected=%llu\n", (long long)st.st_size,
			 (unsigned long long)ATV_LINUX_ELF_BYTES);
		log(line);
		return -1;
	}
	if (file_crc32_flags(path, &crc, 0) || crc != ATV_LINUX_ELF_CRC32) {
		snprintf(line, sizeof(line),
			 "Package check FAIL: linux.elf crc=0x%08x expected=0x%08x\n", crc, ATV_LINUX_ELF_CRC32);
		log(line);
		return -1;
	}
	snprintf(line, sizeof(line), "Package check OK: linux.elf %llu bytes crc=0x%08x\n",
		 (unsigned long long)ATV_LINUX_ELF_BYTES, ATV_LINUX_ELF_CRC32);
	log(line);
#else
	(void)crc;
	snprintf(line, sizeof(line), "Package check OK: linux.elf present (%lld bytes; CRC not baked)\n",
		 (long long)st.st_size);
	log(line);
#endif
	return 0;
}

int atv_boot_assets_verify(const char *boot_root, atv_boot_verify_log_fn log)
{
	char path[192], line[320];
	unsigned failures = 0;
	unsigned checked = (unsigned)(sizeof(atv_boot_specs) / sizeof(atv_boot_specs[0]));

	for (unsigned i = 0; i < checked; i++) {
		const struct atv_boot_spec *s = &atv_boot_specs[i];
		struct stat st;
		unsigned int crc = 0;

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
			continue;
		}
		if (file_crc32(path, &crc) || crc != s->crc32) {
			snprintf(line, sizeof(line),
				 "Boot verify FAIL: %s crc=0x%08x expected=0x%08x (partial/corrupt HDD copy)\n",
				 s->name, crc, s->crc32);
			log(line);
			failures++;
			continue;
		}
		snprintf(line, sizeof(line), "Boot verify OK: %s %llu bytes crc=0x%08x\n", s->name, s->bytes,
			 s->crc32);
		log(line);
	}

	snprintf(line, sizeof(line), "Boot verify summary: %u checked, %u mismatch — PKG build %s\n", checked,
		 failures, ATV_BUILD_ID);
	log(line);
	return failures ? -1 : 0;
}

int atv_boot_path_preflight(const char *boot_root, atv_boot_verify_log_fn log)
{
	char path[192], line[384];
	char report[2048];
	size_t pos = 0;
	unsigned failures = 0;
	static const struct atv_boot_spec required[] = {
		{"bzImage", ATV_KERNEL_BYTES, ATV_KERNEL_CRC32},
		{"bzImage-baikal", ATV_KERNEL_BAIKAL_BYTES, ATV_KERNEL_BAIKAL_CRC32},
		{"initramfs.cpio.xz", ATV_INITRD_BYTES, ATV_INITRD_CRC32},
		{"bootargs.txt", ATV_BOOTARGS_BYTES, ATV_BOOTARGS_CRC32},
		{"vram.txt", ATV_VRAM_BYTES, ATV_VRAM_CRC32},
	};

	pos += (size_t)snprintf(report + pos, sizeof(report) - pos,
				"boot_root=%s\nbuild=%s\n", boot_root ? boot_root : "(null)", ATV_BUILD_ID);
	if (!boot_root || !boot_root[0]) {
		log("Boot path preflight FAIL: boot_root is empty\n");
		return -1;
	}
	if (path_looks_like_usb(boot_root)) {
		log("Boot path preflight FAIL: boot_root looks like USB — HDD-only required\n");
		return -1;
	}

	for (unsigned i = 0; i < sizeof(required) / sizeof(required[0]); i++) {
		const struct atv_boot_spec *s = &required[i];
		struct stat st;

		snprintf(path, sizeof(path), "%s/%s", boot_root, s->name);
		if (path_stat_local(path, &st)) {
			snprintf(line, sizeof(line),
				 "Boot path preflight FAIL: missing %s (expected %s)\n", s->name, path);
			log(line);
			pos += (size_t)snprintf(report + pos, sizeof(report) - pos, "MISSING %s\n", path);
			failures++;
			continue;
		}
		if (!S_ISREG(st.st_mode) || st.st_size <= 0) {
			snprintf(line, sizeof(line), "Boot path preflight FAIL: %s not a regular file\n", path);
			log(line);
			pos += (size_t)snprintf(report + pos, sizeof(report) - pos, "BADTYPE %s\n", path);
			failures++;
			continue;
		}
		if ((unsigned long long)st.st_size != s->bytes) {
			snprintf(line, sizeof(line),
				 "Boot path preflight FAIL: %s size=%lld expected=%llu\n", path,
				 (long long)st.st_size, s->bytes);
			log(line);
			pos += (size_t)snprintf(report + pos, sizeof(report) - pos,
						"SIZE %s got=%lld want=%llu\n", path, (long long)st.st_size,
						s->bytes);
			failures++;
		} else {
			snprintf(line, sizeof(line), "Boot path preflight OK: %s (%llu bytes)\n", path, s->bytes);
			log(line);
			pos += (size_t)snprintf(report + pos, sizeof(report) - pos, "OK %s %llu\n", path, s->bytes);
		}
	}

	pos += (size_t)snprintf(report + pos, sizeof(report) - pos,
				"result=%s\nbaikal_payload_selects=%s/bzImage-baikal\n",
				failures ? "FAIL" : "OK", boot_root);
	snprintf(path, sizeof(path), "%s/logs/boot-path-check.log", ROOT);
	if (pos > sizeof(report))
		pos = sizeof(report);
	(void)atv_hdd_ensure_logs_dir();
	if (atv_hdd_write_file(path, report, pos))
		log("WARN: boot-path-check.log write failed (need root HDD I/O)\n");
	snprintf(line, sizeof(line), "Boot path preflight summary: %u missing/wrong — see logs/boot-path-check.log\n",
		 failures);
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

int atv_in_app_preflight(atv_boot_verify_log_fn log)
{
	/* Hard fail only on USB-path policy. SFO is advisory (Library cache / open
	 * races must not brick boot). linux.elf is checked after assets open. */
	unsigned failures = 0;

	if (atv_hdd_only_paths_ok(log))
		failures++;
	(void)atv_sfo_app_ver_check(log);
	return failures ? -1 : 0;
}

/* ---- HDD log capture (FTP: logs/in-app-preflight.log, boot-verify-crc.log) ---- */
#define ATV_PREFLIGHT_CAP_MAX 12288
static char g_preflight_cap[ATV_PREFLIGHT_CAP_MAX];
static size_t g_preflight_cap_len;
static atv_boot_verify_log_fn g_preflight_ui;
static char g_crc_cap[ATV_PREFLIGHT_CAP_MAX];
static size_t g_crc_cap_len;
static int g_crc_mode;

static void atv_buf_append(char *buf, size_t *len, size_t max, const char *line)
{
	size_t n;
	if (!line || !buf || !len || max < 2)
		return;
	n = strlen(line);
	if (n == 0)
		return;
	if (*len + n + 2 >= max)
		return;
	memcpy(buf + *len, line, n);
	*len += n;
	if (line[n - 1] != '\n' && *len + 1 < max)
		buf[(*len)++] = '\n';
	buf[*len] = 0;
}

static void atv_preflight_cap_reset(void)
{
	g_preflight_cap_len = 0;
	g_preflight_cap[0] = 0;
}

void atv_preflight_capture_begin(atv_boot_verify_log_fn ui)
{
	g_preflight_ui = ui;
	g_crc_mode = 0;
	atv_preflight_cap_reset();
}

void atv_preflight_capture_line(const char *line)
{
	if (!line)
		return;
	if (g_preflight_ui)
		g_preflight_ui(line);
	atv_buf_append(g_preflight_cap, &g_preflight_cap_len, sizeof(g_preflight_cap), line);
	if (g_crc_mode)
		atv_buf_append(g_crc_cap, &g_crc_cap_len, sizeof(g_crc_cap), line);
}

atv_boot_verify_log_fn atv_preflight_capture_fn(void)
{
	return atv_preflight_capture_line;
}

static int atv_write_root_log(const char *name, const char *body, size_t body_len)
{
	char path[sizeof(ROOT) + 64];
	if (atv_hdd_ensure_logs_dir())
		return -1;
	snprintf(path, sizeof(path), "%s/logs/%s", ROOT, name);
	return atv_hdd_write_file(path, body, body_len);
}

static void atv_cap_section(const char *title)
{
	char line[160];
	snprintf(line, sizeof(line), "\n== %s ==\n", title);
	atv_preflight_capture_line(line);
}

int atv_in_app_checks_log_to_hdd(atv_boot_verify_log_fn ui)
{
	char header[320];
	int hard = 0;
	int crc_rc;

	g_preflight_ui = ui;
	snprintf(header, sizeof(header),
		 "\n==== in-app checks (post-root) ====\nbuild=%s\napp_ver=%s\nroot=%s\n",
		 ATV_BUILD_ID, ATV_APP_VER, ROOT);
	atv_preflight_capture_line(header);

	atv_cap_section("HDD-only paths");
	if (atv_hdd_only_paths_ok(atv_preflight_capture_line))
		hard = 1;

	atv_cap_section("SFO APP_VER");
	(void)atv_sfo_app_ver_check(atv_preflight_capture_line);

	/*
	 * linux.elf lives under /app0/assets. After jailbreak elevation the
	 * sandbox often cannot see /app0 (ENOENT) even when the pre-root check
	 * already passed. Never hard-fail boot on a post-root /app0 re-check —
	 * that aborted b213 before install_boot could refresh a stale initrd.
	 */
	atv_cap_section("package linux.elf (advisory post-root)");
	if (atv_package_linux_elf_check(atv_preflight_capture_line))
		atv_preflight_capture_line(
			"NOTE: post-root /app0 miss is OK if pre-root linux.elf CRC passed; continuing\n");

	atv_cap_section("package-build-id stamp");
	atv_package_build_stamp_note(atv_preflight_capture_line);
	atv_preflight_capture_line(
		"NOTE: stamp/CRC mismatch is repaired by install_boot refresh — not a hard fail here\n");

	atv_cap_section("boot/ size+CRC verify (pre-refresh snapshot)");
	g_crc_cap_len = 0;
	g_crc_cap[0] = 0;
	g_crc_mode = 1;
	snprintf(header, sizeof(header), "build=%s\nboot_root=%s/boot\n", ATV_BUILD_ID, ROOT);
	atv_preflight_capture_line(header);
	crc_rc = atv_boot_assets_verify(ROOT "/boot", atv_preflight_capture_line);
	g_crc_mode = 0;
	snprintf(header, sizeof(header), "boot_verify_rc=%d (stale OK until install_boot)\n", crc_rc);
	atv_preflight_capture_line(header);

	atv_cap_section("boot path preflight (pre-refresh snapshot)");
	(void)atv_boot_path_preflight(ROOT "/boot", atv_preflight_capture_line);

	snprintf(header, sizeof(header), "\n==== result: %s ====\n",
		 hard ? "HARD_FAIL (USB/HDD policy only)" : "OK_OR_WARN (continue to boot refresh)");
	atv_preflight_capture_line(header);

	if (atv_write_root_log("in-app-preflight.log", g_preflight_cap, g_preflight_cap_len)) {
		if (ui)
			ui("WARN: could not write logs/in-app-preflight.log\n");
	} else if (ui) {
		ui("Wrote logs/in-app-preflight.log (HDD)\n");
	}

	if (atv_write_root_log("boot-verify-crc.log", g_crc_cap, g_crc_cap_len)) {
		if (ui)
			ui("WARN: could not write logs/boot-verify-crc.log\n");
	} else if (ui) {
		ui("Wrote logs/boot-verify-crc.log (HDD)\n");
	}

	return hard ? -1 : 0;
}
