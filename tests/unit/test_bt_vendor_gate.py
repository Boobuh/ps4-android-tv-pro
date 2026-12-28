"""b309: the Bluetooth HAL's vendor library with the pairing authentication gate and
Linux-style active links (releases/release-1.0/tools/libbt-vendor). The C test drives
the real source with fake linker/libc calls and a fake HAL executable image (program
headers, .dynamic, JMPREL, GOT), replaying the HCI order of the failed pairing
(2026-12-28 02:42:57) and the controller feature reports that decide sniff mode."""
import pathlib
import re
import shutil
import subprocess
import tempfile

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]
REL = ROOT / "releases" / "release-1.0"
SRC = REL / "tools" / "libbt-vendor" / "libbt-vendor.c"
BUILD = ROOT / "scripts" / "atv-runtime-tools-build.sh"
OVERLAY_LIB = REL / "hdd-overlay" / "system" / "lib64" / "libbt-vendor.so"

HARNESS = r'''
#include <assert.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#define dlopen fake_dlopen
#define dlsym fake_dlsym
#define dlclose fake_dlclose
#define getauxval fake_getauxval
#define mprotect fake_mprotect
#define eventfd fake_eventfd
#define poll fake_poll
#define clock_gettime fake_clock_gettime
#define read fake_read
#define write fake_write
#define __system_property_get fake_prop
#define __android_log_print fake_log
#include "libbt-vendor.c"

static char logbuf[16384];
static size_t logn;
int fake_log(int prio, const char *tag, const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	logn += snprintf(logbuf + logn, sizeof logbuf - logn, "%d %s: ", prio, tag);
	logn += vsnprintf(logbuf + logn, sizeof logbuf - logn, fmt, ap);
	logn += snprintf(logbuf + logn, sizeof logbuf - logn, "\n");
	va_end(ap);
	return 0;
}
static int logged(const char *s) { return strstr(logbuf, s) != 0; }

static char prop[92], sniffprop[92];
int fake_prop(const char *name, char *v)
{
	const char *val = !strcmp(name, "persist.atv.btgate") ? prop
		: !strcmp(name, "persist.atv.btsniff") ? sniffprop : 0;
	assert(val);
	strcpy(v, val);
	return (int)strlen(val);
}

static long clock_ms = 5000;
int fake_clock_gettime(int id, struct atv_timespec *t)
{
	assert(id == CLOCK_MONOTONIC);
	t->tv_sec = clock_ms / 1000;
	t->tv_nsec = (clock_ms % 1000) * 1000000;
	return 0;
}

static int wakes;
int fake_eventfd(unsigned int v, int flags) { assert(v == 0 && flags == (EFD_CLOEXEC | EFD_NONBLOCK)); return 99; }
ssize_t fake_write(int fd, const void *p, size_t n) { assert(fd == 99 && n == 8 && *(const u64 *)p == 1); wakes++; return 8; }
ssize_t fake_read(int fd, void *p, size_t n) { assert(fd == 99 && n == 8); (void)p; return -1; }

typedef void (*step_fn)(void);
static step_fn steps[4];
static int nsteps, polls, sends;
int fake_poll(struct atv_pollfd *pf, unsigned long n, int timeout)
{
	assert(n == 1 && pf->fd == 99 && pf->events == POLLIN && timeout > 0 && timeout <= GATE_MAX_MS);
	if (polls < nsteps) {
		int before = sends;
		steps[polls++]();
		assert(sends == before);	/* the held command is still held */
		clock_ms += 10;
		return 1;
	}
	polls++;
	clock_ms += timeout;	/* nothing arrived: the whole wait passes */
	return 0;
}

/* The fake HAL executable: program headers, .dynamic, JMPREL, symbols, GOT. */
enum { S_WRITEV = 1, S_WRITE, S_WRITE_CHK, S_READ, S_READ_CHK, S_SELECT, NSYM };
typedef struct {
	elf_phdr ph[3];
	elf_dyn dyn[5];
	elf_rela rela[7];
	elf_sym sym[NSYM];
	char str[64];
	void *got[8];
} img_t;
static img_t img;
static int no_phdr, mprotects, last_prot;
unsigned long fake_getauxval(unsigned long t)
{
	if (t == AT_PHDR) return no_phdr ? 0 : (unsigned long)img.ph;
	if (t == AT_PHNUM) return 3;
	if (t == AT_PAGESZ) return 4096;
	assert(0);
	return 0;
}
int fake_mprotect(void *a, size_t n, int prot)
{
	assert(((u64)a & 4095) == 0 && n == 4096);
	mprotects++;
	last_prot = prot;
	return 0;
}

static u8 out[512];
static size_t outn;
static int last_fd, last_cnt;
static const struct atv_iovec *last_iov;
static ssize_t real_writev_fake(int fd, const struct atv_iovec *v, int cnt)
{
	sends++; last_fd = fd; last_iov = v; last_cnt = cnt; outn = 0;
	for (int i = 0; i < cnt; i++) { memcpy(out + outn, v[i].iov_base, v[i].iov_len); outn += v[i].iov_len; }
	return (ssize_t)outn;
}
static ssize_t real_write_fake(int fd, const void *p, size_t n) { sends++; last_fd = fd; memcpy(out, p, n); outn = n; return (ssize_t)n; }
static ssize_t real_write_chk_fake(int fd, const void *p, size_t n, size_t sz) { assert(sz >= n); return real_write_fake(fd, p, n); }
static u8 inq[8][300];
static size_t inlen[8];
static int inhead, intail;
static ssize_t real_read_fake(int fd, void *p, size_t n)
{
	(void)fd;
	if (inhead == intail) return -1;
	assert(n >= inlen[inhead % 8]);
	memcpy(p, inq[inhead % 8], inlen[inhead % 8]);
	return (ssize_t)inlen[inhead++ % 8];
}
static ssize_t real_read_chk_fake(int fd, void *p, size_t n, size_t sz) { assert(sz >= n); return real_read_fake(fd, p, n); }
static int real_select_fake(void) { return 0; }

static void image_setup(int relocated)
{
	const char *names[NSYM] = { "", "writev", "write", "__write_chk", "read", "__read_chk", "select" };
	u64 base = relocated ? (u64)&img : 0;	/* glibc relocates .dynamic in place, bionic does not */
	size_t o = 1;
	memset(&img, 0, sizeof img);
	img.ph[0] = (elf_phdr){ PT_PHDR, 4, 0, offsetof(img_t, ph), 0, sizeof img.ph, sizeof img.ph, 8 };
	img.ph[1] = (elf_phdr){ PT_DYNAMIC, 6, 0, offsetof(img_t, dyn), 0, sizeof img.dyn, sizeof img.dyn, 8 };
	img.ph[2] = (elf_phdr){ PT_GNU_RELRO, 4, 0, offsetof(img_t, got), 0, sizeof img.got, sizeof img.got, 1 };
	img.dyn[0] = (elf_dyn){ DT_JMPREL, base + offsetof(img_t, rela) };
	img.dyn[1] = (elf_dyn){ DT_PLTRELSZ, sizeof img.rela };
	img.dyn[2] = (elf_dyn){ DT_SYMTAB, base + offsetof(img_t, sym) };
	img.dyn[3] = (elf_dyn){ DT_STRTAB, base + offsetof(img_t, str) };
	img.dyn[4] = (elf_dyn){ DT_NULL, 0 };
	for (int i = 1; i < NSYM; i++) {
		img.sym[i].st_name = (u32)o;
		strcpy(img.str + o, names[i]);
		o += strlen(names[i]) + 1;
		img.rela[i - 1] = (elf_rela){ offsetof(img_t, got) + (u64)i * 8, ((u64)i << 32) | R_X86_64_JUMP_SLOT, 0 };
	}
	/* an address-taken read (GLOB_DAT, not a PLT slot): never touched */
	img.rela[6] = (elf_rela){ offsetof(img_t, got) + 7 * 8, ((u64)S_READ << 32) | 6, 0 };
	img.got[S_WRITEV] = (void *)real_writev_fake;
	img.got[S_WRITE] = (void *)real_write_fake;
	img.got[S_WRITE_CHK] = (void *)real_write_chk_fake;
	img.got[S_READ] = (void *)real_read_fake;
	img.got[S_READ_CHK] = (void *)real_read_chk_fake;
	img.got[S_SELECT] = (void *)real_select_fake;
	img.got[7] = (void *)real_read_fake;
}

#define WRITEV ((ssize_t (*)(int, const struct atv_iovec *, int))img.got[S_WRITEV])
#define WRITE ((ssize_t (*)(int, const void *, size_t))img.got[S_WRITE])
#define WRITE_CHK ((ssize_t (*)(int, const void *, size_t, size_t))img.got[S_WRITE_CHK])
#define READ ((ssize_t (*)(int, void *, size_t))img.got[S_READ])
#define READ_CHK ((ssize_t (*)(int, void *, size_t, size_t))img.got[S_READ_CHK])

static void queue(const u8 *e, size_t n) { memcpy(inq[intail % 8], e, n); inlen[intail++ % 8] = n; }
static void hal_read(const u8 *e, size_t n) { u8 b[300]; queue(e, n); assert(READ(7, b, sizeof b) == (ssize_t)n && !memcmp(b, e, n)); }
/* what the HAL gets back for e */
static void hal_read_as(const u8 *e, size_t n, u8 *b) { queue(e, n); assert(READ(7, b, 300) == (ssize_t)n); }
static size_t local_features(u8 *p, int st)
{
	const u8 f[8] = { 0xff, 0xfe, 0x8f, 0xfe, 0xdb, 0xff, 0x7b, 0x87 };	/* 88W8897 with sniff and SSR */
	p[0] = 4; p[1] = 0x0e; p[2] = 12; p[3] = 1; p[4] = 0x03; p[5] = 0x10; p[6] = (u8)st;
	memcpy(p + 7, f, 8);
	return 15;
}
static size_t ext_features(u8 *p, int page)
{
	const u8 f[8] = { 0xff, 0xfe, 0x8f, 0xfe, 0xdb, 0xff, 0x7b, 0x87 };
	p[0] = 4; p[1] = 0x0e; p[2] = 14; p[3] = 1; p[4] = 0x04; p[5] = 0x10; p[6] = 0; p[7] = (u8)page; p[8] = 2;
	memcpy(p + 9, f, 8);
	return 17;
}
static void hal_read_chk(const u8 *e, size_t n) { u8 b[300]; queue(e, n); assert(READ_CHK(7, b, sizeof b, sizeof b) == (ssize_t)n); }
static void hal_send_fd(int fd, const u8 *c, size_t n)
{
	struct atv_iovec v[2] = { { (void *)c, 1 }, { (void *)(c + 1), n - 1 } };
	int before = sends;
	assert(WRITEV(fd, v, 2) == (ssize_t)n);
	assert(sends == before + 1 && last_fd == fd && last_iov == v && last_cnt == 2);	/* the HAL's own iovec */
	assert(outn == n && !memcmp(out, c, n));	/* bytes unchanged */
}
static void hal_send(const u8 *c, size_t n) { hal_send_fd(7, c, n); }

static size_t cmd(u8 *p, unsigned op, unsigned h, unsigned plen)
{
	p[0] = 1; p[1] = (u8)op; p[2] = (u8)(op >> 8); p[3] = (u8)plen; p[4] = (u8)h; p[5] = (u8)(h >> 8);
	memset(p + 6, 0x33, plen - 2);
	return 4 + plen;
}
static size_t conn(u8 *p, unsigned h, int status, int type)
{
	p[0] = 4; p[1] = 0x03; p[2] = 11; p[3] = (u8)status; p[4] = (u8)h; p[5] = (u8)(h >> 8);
	memset(p + 6, 0xab, 6); p[12] = (u8)type; p[13] = 0;
	return 14;
}
static size_t done(u8 *p, unsigned code, unsigned h, unsigned len)
{
	p[0] = 4; p[1] = (u8)code; p[2] = (u8)len; p[3] = 0; p[4] = (u8)h; p[5] = (u8)(h >> 8);
	memset(p + 6, 0, len - 3);
	return 3 + len;
}
static size_t status(u8 *p, int st, unsigned op)
{
	p[0] = 4; p[1] = 0x0f; p[2] = 4; p[3] = (u8)st; p[4] = 1; p[5] = (u8)op; p[6] = (u8)(op >> 8);
	return 7;
}
static size_t disc(u8 *p, unsigned h) { p[0] = 4; p[1] = 0x05; p[2] = 4; p[3] = 0; p[4] = (u8)h; p[5] = (u8)(h >> 8); p[6] = 0x13; return 7; }

static void s_version_features(void) { u8 e[32]; hal_read(e, done(e, 0x0c, 1, 8)); hal_read(e, done(e, 0x0b, 1, 11)); }
static void s_packet(void) { u8 e[32]; hal_read(e, done(e, 0x1d, 1, 5)); }
static void s_clock(void) { u8 e[32]; hal_read(e, done(e, 0x1c, 1, 5)); }
static void s_disc4(void) { u8 e[32]; hal_read(e, disc(e, 4)); }
static void s_version11(void) { u8 e[32]; hal_read_chk(e, done(e, 0x0c, 11, 8)); }

static int base_inits, base_ops[16], base_cleanups, hci_at_close = 99, dlopens, dlcloses, dlopen_fail;
static unsigned char addr[6];
static int base_init(const void *cb, unsigned char *a) { assert(cb == (const void *)0x1234 && a == addr); base_inits++; return 0; }
static int base_op(int op, void *param)
{
	base_ops[op]++;
	if (op == BT_VND_OP_USERIAL_OPEN) { for (int i = 0; i < 4; i++) ((int *)param)[i] = 7; return 1; }
	if (op == BT_VND_OP_USERIAL_CLOSE) hci_at_close = hci;
	return 0;
}
static void base_cleanup(void) { base_cleanups++; }
static const bt_vendor_interface_t fake_base = { sizeof fake_base, base_init, base_op, base_cleanup };
void *fake_dlopen(const char *path, int flags)
{
	assert(!strcmp(path, "/vendor/lib64/libbt-vendor.so") && flags == RTLD_NOW);
	dlopens++;
	return dlopen_fail ? 0 : (void *)0x5678;
}
void *fake_dlsym(void *h, const char *name) { assert(h == (void *)0x5678 && !strcmp(name, "BLUETOOTH_VENDOR_LIB_INTERFACE")); return (void *)&fake_base; }
int fake_dlclose(void *h) { assert(h == (void *)0x5678); dlcloses++; return 0; }

static void run(const char *mode)
{
	const bt_vendor_interface_t *v = &BLUETOOTH_VENDOR_LIB_INTERFACE;
	const void *cb = (const void *)0x1234;
	int fds[4] = { -1, -1, -1, -1 };
	u8 p[64];
	long t;
	int w, mp;

	image_setup(!strcmp(mode, "relocated"));
	if (!strcmp(mode, "nobase")) {
		dlopen_fail = 1;
		assert(v->init(cb, addr) == -1 && v->op(BT_VND_OP_USERIAL_OPEN, fds) == -1);
		assert(logged("6 atv-bt-gate: cannot load /vendor/lib64/libbt-vendor.so: Bluetooth stays off"));
		v->cleanup();
		assert(dlcloses == 0);
		return;
	}
	if (!strcmp(mode, "nophdr")) {
		no_phdr = 1;
		assert(v->init(cb, addr) == 0 && v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1 && fds[0] == 7);
		assert(img.got[S_WRITEV] == (void *)real_writev_fake && mprotects == 0);
		assert(logged("6 atv-bt-gate: authentication gate and sniff setting off: the HAL's HCI calls could not be hooked (0)"));
		return;
	}
	if (!strcmp(mode, "bothoff")) {
		strcpy(prop, "0");
		strcpy(sniffprop, "1");
		assert(v->init(cb, addr) == 0 && v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1);
		assert(img.got[S_WRITEV] == (void *)real_writev_fake && img.got[S_READ] == (void *)real_read_fake && mprotects == 0);
		assert(logged("authentication gate off (persist.atv.btgate=0)") && logged("sniff mode as Android sets it (persist.atv.btsniff=1)"));
		return;
	}

	/* the exported interface forwards to the base library, loaded by its full path */
	assert(v->size == sizeof *v);
	assert(v->init(cb, addr) == 0 && dlopens == 1 && base_inits == 1);
	assert(v->op(0, 0) == 0 && base_ops[0] == 1);
	assert(img.got[S_WRITEV] == (void *)real_writev_fake && mprotects == 0);	/* nothing before the socket */

	/* USERIAL_OPEN hooks the five HCI calls of the HAL executable, nothing else */
	assert(v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1 && fds[0] == 7 && base_ops[3] == 1);
	assert(img.got[S_WRITEV] == (void *)hook_writev && img.got[S_WRITE] == (void *)hook_write);
	assert(img.got[S_WRITE_CHK] == (void *)hook_write_chk && img.got[S_READ] == (void *)hook_read);
	assert(img.got[S_READ_CHK] == (void *)hook_read_chk);
	assert(img.got[S_SELECT] == (void *)real_select_fake && img.got[7] == (void *)real_read_fake);
	assert(real_writev == real_writev_fake && real_read == real_read_fake && real_read_chk == real_read_chk_fake);
	assert(mprotects == 10 && last_prot == PROT_READ);	/* writable for the store, then RELRO again */
	assert(logged("4 atv-bt-gate: authentication gate on: pairing waits until the controller has set up the link (at most 1000 ms)"));
	if (!strcmp(mode, "relocated"))
		return;

	/* sniff off: the controller's sniff and sniff-subrating bits are hidden from the stack */
	{
		u8 e[32], b[300];
		size_t n = local_features(e, 0);
		hal_read_as(e, n, b);
		assert(b[7] == 0x7f && b[12] == 0xfd);	/* byte 0 bit 7 and byte 5 bit 1 cleared */
		assert(!memcmp(b, e, 7) && !memcmp(b + 8, e + 8, 4) && !memcmp(b + 13, e + 13, 2));	/* nothing else */
		assert(logged("4 atv-bt-gate: sniff mode off: links stay active as on Linux (full pad audio and input rate)"));
		n = ext_features(e, 0);
		hal_read_as(e, n, b);
		assert(b[9] == 0x7f && b[14] == 0xfd && !memcmp(b, e, 9));
		n = ext_features(e, 1);	/* page 1 (host features) unchanged */
		hal_read_as(e, n, b);
		assert(!memcmp(b, e, n));
		n = local_features(e, 0x0c);	/* a failed command is passed as it is */
		hal_read_as(e, n, b);
		assert(!memcmp(b, e, n));
		n = local_features(e, 0);
		e[4] = 0x05;	/* another command's result */
		hal_read_as(e, n, b);
		assert(!memcmp(b, e, n));
		{ size_t m = logn; n = local_features(e, 0); hal_read_as(e, n, b); assert(logn == m); }	/* said once */
	}

	/* the 02:42:57 order: authentication right behind the four link procedures */
	hal_read(p, conn(p, 1, 0, 1));
	hal_send(p, cmd(p, 0x041d, 1, 2));
	hal_send(p, cmd(p, 0x041b, 1, 2));
	hal_send(p, cmd(p, 0x041f, 1, 2));
	hal_send(p, cmd(p, 0x040f, 1, 4));
	steps[0] = s_version_features; steps[1] = s_packet; steps[2] = s_clock; nsteps = 3; polls = 0;
	t = clock_ms; w = wakes;
	hal_send(p, cmd(p, 0x0411, 1, 2));
	assert(polls == 3 && clock_ms - t == 30 && wakes == w + 4);
	assert(logged("4 atv-bt-gate: authentication on link 0x001 held 30 ms until the controller finished: version features clock-offset packet-type"));

	/* procedures finished: authentication leaves at once */
	nsteps = 0; polls = 0;
	hal_send(p, cmd(p, 0x0411, 1, 2));
	assert(polls == 0);

	/* the controller never answers: sent after GATE_MAX_MS, never later */
	hal_read(p, conn(p, 2, 0, 1));
	hal_send(p, cmd(p, 0x041b, 2, 2));
	polls = 0; t = clock_ms;
	hal_send(p, cmd(p, 0x0411, 2, 2));
	assert(polls == 1 && clock_ms - t == GATE_MAX_MS);
	assert(logged("5 atv-bt-gate: authentication on link 0x002 sent after 1000 ms; still running: features"));

	/* a refused procedure (Command_Status error) never completes: no wait for it */
	hal_read(p, conn(p, 3, 0, 1));
	hal_send(p, cmd(p, 0x041b, 3, 2));
	hal_read(p, status(p, 0x0c, 0x041b));
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 3, 2));
	assert(polls == 0);

	/* the link drops while authentication waits: it leaves at once */
	hal_read(p, conn(p, 4, 0, 1));
	hal_send(p, cmd(p, 0x041d, 4, 2));
	steps[0] = s_disc4; nsteps = 1; polls = 0;
	hal_send(p, cmd(p, 0x0411, 4, 2));
	assert(polls == 1);
	nsteps = 0;

	/* HCI_Reset forgets every link */
	hal_read(p, conn(p, 5, 0, 1));
	hal_send(p, cmd(p, 0x041d, 5, 2));
	{ const u8 reset[4] = { 1, 0x03, 0x0c, 0 }; hal_send(reset, 4); }
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 5, 2));
	assert(polls == 0);

	/* SCO links, failed connections and cut packets are not tracked */
	hal_read(p, conn(p, 6, 0, 0));
	hal_read(p, conn(p, 8, 0x04, 1));
	{ size_t n = conn(p, 9, 0, 1); hal_read(p, n - 1); }
	hal_send(p, cmd(p, 0x041d, 6, 2));
	hal_send(p, cmd(p, 0x041d, 8, 2));
	hal_send(p, cmd(p, 0x041d, 9, 2));
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 6, 2));
	hal_send(p, cmd(p, 0x0411, 8, 2));
	hal_send(p, cmd(p, 0x0411, 9, 2));
	assert(polls == 0);

	/* the controller refusing authentication anyway is logged */
	hal_read(p, status(p, 0x0c, 0x0411));
	assert(logged("5 atv-bt-gate: the controller refused authentication on link 0x009 (status 0x0c)"));

	/* other descriptors pass untouched, even an authentication for a waiting link */
	hal_read(p, conn(p, 10, 0, 1));
	hal_send(p, cmd(p, 0x041d, 10, 2));
	polls = 0;
	hal_send_fd(8, p, cmd(p, 0x0411, 10, 2));
	assert(polls == 0);

	/* write and __write_chk are gated too; __read_chk feeds the gate */
	hal_read_chk(p, conn(p, 11, 0, 1));
	{ size_t n = cmd(p, 0x041d, 11, 2); assert(WRITE(7, p, n) == (ssize_t)n); }
	steps[0] = s_version11; nsteps = 1; polls = 0;
	{ size_t n = cmd(p, 0x0411, 11, 2); int before = sends; assert(WRITE_CHK(7, p, n, sizeof p) == (ssize_t)n && sends == before + 1); }
	assert(polls == 1);
	nsteps = 0;

	/* USERIAL_CLOSE stops gating before the base library closes the socket */
	assert(v->op(BT_VND_OP_USERIAL_CLOSE, 0) == 0 && hci_at_close == -1);
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 10, 2));	/* link 10 still has a procedure running */
	assert(polls == 0);

	/* cleanup unloads the base library; the next start loads it again, hooks stay */
	v->cleanup();
	assert(base_cleanups == 1 && dlcloses == 1 && v->op(0, 0) == -1);
	assert(v->init(cb, addr) == 0 && dlopens == 2);
	mp = mprotects;
	assert(v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1);
	assert(mprotects == mp && real_writev == real_writev_fake);	/* no hook calling itself */
	hal_send(p, cmd(p, 0x0c03, 0, 2));

	/* gate kill switch: authentication as Android sends it, sniff still off */
	assert(v->op(BT_VND_OP_USERIAL_CLOSE, 0) == 0);
	strcpy(prop, "0");
	assert(v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1);
	assert(logged("4 atv-bt-gate: authentication gate off (persist.atv.btgate=0): pairing as Android sends it"));
	hal_read(p, conn(p, 12, 0, 1));
	hal_send(p, cmd(p, 0x041d, 12, 2));
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 12, 2));
	assert(polls == 0);
	{ u8 b[300]; size_t n = local_features(p, 0); hal_read_as(p, n, b); assert(b[7] == 0x7f); }

	/* sniff kill switch: feature reports pass unchanged, the gate works again */
	assert(v->op(BT_VND_OP_USERIAL_CLOSE, 0) == 0);
	strcpy(prop, "");
	strcpy(sniffprop, "1");
	assert(v->op(BT_VND_OP_USERIAL_OPEN, fds) == 1);
	assert(logged("4 atv-bt-gate: sniff mode as Android sets it (persist.atv.btsniff=1)"));
	{ u8 b[300]; size_t n = local_features(p, 0); hal_read_as(p, n, b); assert(!memcmp(b, p, n)); }
	hal_read(p, conn(p, 13, 0, 1));
	hal_send(p, cmd(p, 0x041b, 13, 2));
	polls = 0;
	hal_send(p, cmd(p, 0x0411, 13, 2));
	assert(polls == 1);	/* held, then sent after the bound */
}

int main(int argc, char **argv)
{
	run(argc > 1 ? argv[1] : "");
	printf("%s", logbuf);
	puts("libbt-vendor gate: ok");
	return 0;
}
'''


@pytest.fixture(scope="module")
def harness():
    cc = shutil.which("cc") or shutil.which("gcc")
    if not cc:
        pytest.skip("no C compiler")
    with tempfile.TemporaryDirectory() as tmp:
        src = pathlib.Path(tmp) / "t.c"
        exe = pathlib.Path(tmp) / "t"
        src.write_text(HARNESS)
        subprocess.run([cc, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-I", str(SRC.parent),
                        str(src), "-o", str(exe)], check=True, capture_output=True, text=True)
        yield exe


@pytest.mark.parametrize("mode", ["", "relocated", "nophdr", "nobase", "bothoff"])
def test_gate_holds_authentication_and_keeps_links_active(harness, mode):
    r = subprocess.run([str(harness), mode], capture_output=True, text=True, timeout=20, check=False)
    assert r.returncode == 0, (r.stdout, r.stderr)
    assert "libbt-vendor gate: ok" in r.stdout


def test_gate_bound_stays_under_androids_hci_command_timeout():
    s = SRC.read_text()
    ms = int(re.search(r"#define GATE_MAX_MS (\d+)", s).group(1))
    hci_command_timeout_ms = 2000  # Android 13 HCI layer; a held command must leave it half
    assert 0 < ms <= hci_command_timeout_ms // 2


def test_gate_exports_only_the_vendor_interface_and_logs_no_addresses():
    s = SRC.read_text()
    exported = [l for l in s.splitlines() if l.startswith("EXPORT ")]
    assert exported == ["EXPORT const bt_vendor_interface_t BLUETOOTH_VENDOR_LIB_INTERFACE = {"], exported
    assert "%02x:%02x" not in s and "bdaddr[" not in s
    assert '"persist.atv.btgate"' in s and '"persist.atv.btsniff"' in s and '#define TAG "atv-bt-gate"' in s
    assert '"/vendor/lib64/libbt-vendor.so"' in s
    assert "#include" not in s  # bionic ABI declared in the file, never glibc headers


def test_build_makes_a_bionic_shared_library_that_is_never_unloaded():
    b = BUILD.read_text()
    lib = b[b.index("lib*)"):b.index(";;", b.index("lib*)"))]
    for flag in ("-shared", "-fPIC", "-nostdlib", "-fvisibility=hidden", "-Wl,-z,nodelete",
                 "-Wl,--no-as-needed", "-lc -ldl -llog", "-Werror"):
        assert flag in lib, flag
    assert "NODELETE" in lib and "libc.so.6" in lib  # checked on the built file


def test_library_ships_only_when_listed():
    b = BUILD.read_text()
    shipped = re.search(r'^SHIPPED="([^"]*)"', b, re.MULTILINE).group(1).split()
    if "libbt-vendor" in shipped:
        head = OVERLAY_LIB.read_bytes()[:20]
        assert head[:4] == b"\x7fELF" and head[4] == 2 and head[16] == 3  # 64-bit shared object
    else:
        assert not OVERLAY_LIB.exists()  # guardrail: nothing in the overlay until the console proves it
