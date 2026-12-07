#include "atv-hdd-io.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>

extern int ps4_as_root(void (*fn)(void *), void *arg);

struct atv_hdd_op {
	const char *path;
	const void *data;
	size_t len;
	unsigned mode;
	int rc;
	int err;
};

static void atv_hdd_mkdir_body(void *arg)
{
	struct atv_hdd_op *op = arg;
	if (mkdir(op->path, op->mode) && errno != EEXIST) {
		op->rc = -1;
		op->err = errno;
		return;
	}
	op->rc = 0;
	op->err = 0;
}

int atv_hdd_mkdir(const char *path, unsigned mode)
{
	struct atv_hdd_op op = {.path = path, .mode = mode, .rc = -1, .err = EIO};
	if (!path || !path[0])
		return -1;
	if (ps4_as_root(atv_hdd_mkdir_body, &op))
		return -1;
	if (op.rc)
		errno = op.err ? op.err : EIO;
	return op.rc;
}

int atv_hdd_ensure_logs_dir(void)
{
	if (atv_hdd_mkdir(ATV_APP_ROOT, 0755))
		return -1;
	return atv_hdd_mkdir(ATV_APP_ROOT "/logs", 0755);
}

static void atv_hdd_write_body(void *arg)
{
	struct atv_hdd_op *op = arg;
	char tmp[320];
	size_t plen;
	int fd, ok;

	op->rc = -1;
	op->err = EIO;
	if (!op->path || !op->path[0])
		return;
	plen = strlen(op->path);
	if (plen + 6 >= sizeof(tmp)) {
		op->err = ENAMETOOLONG;
		return;
	}
	memcpy(tmp, op->path, plen);
	memcpy(tmp + plen, ".next", 6);

	fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0600);
	if (fd < 0) {
		op->err = errno;
		return;
	}
	ok = 1;
	if (op->len > 0 && write(fd, op->data, op->len) != (ssize_t)op->len)
		ok = 0;
	if (ok && fsync(fd))
		ok = 0;
	close(fd);
	if (!ok) {
		op->err = errno ? errno : EIO;
		unlink(tmp);
		return;
	}
	if (rename(tmp, op->path)) {
		op->err = errno;
		unlink(tmp);
		return;
	}
	op->rc = 0;
	op->err = 0;
}

int atv_hdd_write_file(const char *path, const void *data, size_t len)
{
	struct atv_hdd_op op = {
		.path = path,
		.data = data,
		.len = len,
		.rc = -1,
		.err = EIO,
	};
	if (!path || (!data && len))
		return -1;
	/* Parent logs/ (or other) must exist for rename target dir. */
	{
		const char *slash = strrchr(path, '/');
		if (slash && slash > path) {
			char dir[300];
			size_t dlen = (size_t)(slash - path);
			if (dlen < sizeof(dir)) {
				memcpy(dir, path, dlen);
				dir[dlen] = 0;
				(void)atv_hdd_mkdir(dir, 0755);
			}
		}
	}
	if (ps4_as_root(atv_hdd_write_body, &op))
		return -1;
	if (op.rc)
		errno = op.err ? op.err : EIO;
	return op.rc;
}

int atv_hdd_write_text(const char *path, const char *text)
{
	char buf[8192];
	size_t n;
	if (!text)
		text = "";
	n = strlen(text);
	if (n + 2 > sizeof(buf))
		return atv_hdd_write_file(path, text, n);
	memcpy(buf, text, n);
	if (n == 0 || buf[n - 1] != '\n')
		buf[n++] = '\n';
	buf[n] = 0;
	return atv_hdd_write_file(path, buf, n);
}
