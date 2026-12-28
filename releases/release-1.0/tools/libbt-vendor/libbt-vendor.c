// SPDX-License-Identifier: GPL-2.0
/*
 * libbt-vendor.so: the Bluetooth HAL's vendor library with the pairing
 * authentication gate and Linux-style active links (b309). Every call goes to
 * the base image's /vendor/lib64/libbt-vendor.so (AOSP's Linux vendor library:
 * rfkill, HCI user channel). Two changes, each with its own kill switch:
 *
 * 1. Authentication gate. The Marvell 88W8897 answers HCI Authentication_Requested with
 * Command_Disallowed (0x0c) while the link procedures Android starts right
 * after Connection_Complete are still running on that link
 * (Read_Remote_Version_Information, Read_Remote_Supported_Features,
 * Read_Clock_Offset, Change_Connection_Packet_Type). Android 13 sends it about
 * 19 ms after Connection_Complete (BTM_DELAY_AUTH_MS is compiled in as 0), so
 * pairing from Settings failed whenever the controller had not finished yet
 * (HCI capture 2026-12-28 02:42:57); sent after them it was accepted
 * (02:33:10). The gate makes Authentication_Requested for a link wait until
 * those procedures have completed on it, at most GATE_MAX_MS (Android's HCI
 * command timeout is 2 s). Bytes and their order are never changed.
 *
 * 2. No sniff mode (Linux parity). Android 13 puts a HID gamepad into sniff
 * 30 s after it connects (bta_dm_cfg.cc, "HH for joysticks and gamepad",
 * compiled in, no per-device switch). In sniff the DualSense gets a slot or so
 * per anchor for all of its input reports: its microphone delivered 42 of 100
 * frames per second (2026-12-28 03:09) and every button press waits for the
 * next anchor. Linux never starts sniff on a HID link; ps4-linux-pro got 100
 * mic frames per second on this console. Android starts sniff only when the
 * controller reports the feature (btm_acl.cc check_link_policy), so the sniff
 * and sniff-subrating bits are cleared in the controller's own feature report
 * (Read_Local_Supported_Features, Read_Local_Extended_Features page 0), which
 * the stack reads once per Bluetooth start. Links then stay active.
 *
 * Loading: the HAL (android.hardware.bluetooth@1.1-service.vbt) dlopens
 * "libbt-vendor.so" by name. This image has no x86_64 linker configuration, so
 * the linker searches /system/lib64 before /vendor/lib64 and finds this file
 * (HDD overlay system/lib64); the base library is loaded by its full path.
 * At BT_VND_OP_USERIAL_OPEN the gate learns the HCI socket and points the HAL
 * executable's GOT entries for writev, write, __write_chk, read and __read_chk
 * at the hooks below, which act only on that socket. Linked NODELETE: the HAL
 * dlcloses this library at every Bluetooth stop and the hooks stay in place.
 * Kill switches (read at every Bluetooth start): setprop persist.atv.btgate 0
 * sends authentication as Android does; setprop persist.atv.btsniff 1 keeps
 * Android's sniff mode.
 * Log: logcat tag atv-bt-gate, relayed into boot.log by atv-bt-status.
 * No libc headers (bionic ABI, declared here); built by
 * scripts/atv-runtime-tools-build.sh.
 */
typedef unsigned long size_t;
typedef long ssize_t;
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long u64;

struct atv_iovec { void *iov_base; size_t iov_len; };
struct atv_pollfd { int fd; short events, revents; };
struct atv_timespec { long tv_sec, tv_nsec; };

extern void *dlopen(const char *, int);
extern void *dlsym(void *, const char *);
extern int dlclose(void *);
extern unsigned long getauxval(unsigned long);
extern int mprotect(void *, size_t, int);
extern int eventfd(unsigned int, int);
extern int poll(struct atv_pollfd *, unsigned long, int);
extern int clock_gettime(int, struct atv_timespec *);
extern ssize_t read(int, void *, size_t);
extern ssize_t write(int, const void *, size_t);
extern int __system_property_get(const char *, char *);
extern int __android_log_print(int, const char *, const char *, ...);

#define RTLD_NOW 2
#define AT_PHDR 3
#define AT_PHNUM 5
#define AT_PAGESZ 6
#define PROT_READ 1
#define PROT_WRITE 2
#define EFD_NONBLOCK 04000
#define EFD_CLOEXEC 02000000
#define POLLIN 1
#define CLOCK_MONOTONIC 1
#define EXPORT __attribute__((visibility("default")))
#define TAG "atv-bt-gate"
#define LOGI(...) __android_log_print(4, TAG, __VA_ARGS__)
#define LOGW(...) __android_log_print(5, TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(6, TAG, __VA_ARGS__)

/* ---- the gate: pure state, fed with the HAL's H4 packets ---- */
#define GATE_LINKS 8
#define GATE_MAX_MS 1000
#define OP_AUTH 0x0411
#define OP_RESET 0x0c03
enum { P_VERSION = 1, P_FEATURES = 2, P_CLOCK = 4, P_PACKET = 8 };
#define NAMES(m) ((m) & P_VERSION) ? " version" : "", ((m) & P_FEATURES) ? " features" : "", \
	((m) & P_CLOCK) ? " clock-offset" : "", ((m) & P_PACKET) ? " packet-type" : ""

struct link { u16 handle; u8 used, pending; };
static struct link links[GATE_LINKS];
static int auth_handle = -1;	/* the last Authentication_Requested, for its Command_Status */

static unsigned le16(const u8 *p) { return p[0] | p[1] << 8; }

static unsigned cmd_bit(unsigned op)
{
	switch (op) {
	case 0x041d: return P_VERSION;	/* Read_Remote_Version_Information */
	case 0x041b: return P_FEATURES;	/* Read_Remote_Supported_Features */
	case 0x041f: return P_CLOCK;	/* Read_Clock_Offset */
	case 0x040f: return P_PACKET;	/* Change_Connection_Packet_Type */
	}
	return 0;
}

static unsigned evt_bit(unsigned evt)
{
	switch (evt) {
	case 0x0c: return P_VERSION;	/* Read_Remote_Version_Complete */
	case 0x0b: return P_FEATURES;	/* Read_Remote_Supported_Features_Complete */
	case 0x1c: return P_CLOCK;	/* Read_Clock_Offset_Complete */
	case 0x1d: return P_PACKET;	/* Connection_Packet_Type_Changed */
	}
	return 0;
}

static struct link *link_find(unsigned h)
{
	for (int i = 0; i < GATE_LINKS; i++)
		if (links[i].used && links[i].handle == h)
			return &links[i];
	return 0;
}

static void links_clear(void)
{
	for (int i = 0; i < GATE_LINKS; i++)
		links[i].used = 0;
	auth_handle = -1;
}

/* The HAL sends p (H4: packet type first; n of its bytes, the first 6 when it
 * has them). Returns the handle whose Authentication_Requested must wait (its
 * running procedures in *pending), or -1 to send now. */
static int gate_send(const u8 *p, size_t n, unsigned *pending)
{
	unsigned op, h, b;
	struct link *l;

	if (n < 4 || p[0] != 1)
		return -1;
	op = le16(p + 1);
	if (op == OP_RESET) {
		links_clear();
		return -1;
	}
	if (n < 6 || p[3] < 2)
		return -1;
	h = le16(p + 4) & 0x0fff;
	if (op == OP_AUTH)
		auth_handle = (int)h;
	if (!(l = link_find(h)))
		return -1;
	if ((b = cmd_bit(op))) {
		l->pending |= b;
		return -1;
	}
	if (op != OP_AUTH || !l->pending)
		return -1;
	*pending = l->pending;
	return (int)h;
}

/* The HAL read p: one whole packet (the HCI user channel returns one per read).
 * Returns 1 when a link's running procedures changed, 2 when the controller
 * refused an Authentication_Requested, else 0. */
static int gate_recv(const u8 *p, size_t n)
{
	const u8 *a = p + 3;
	unsigned len, b;
	struct link *l = 0;

	if (n < 3 || p[0] != 4)
		return 0;
	len = p[2];
	if (n < 3 + (size_t)len)
		return 0;
	switch (p[1]) {
	case 0x03:	/* Connection_Complete: status, handle, address, link type, encryption */
		if (len < 11 || a[0] || a[9] != 1)
			return 0;	/* failed, or not an ACL link */
		if (!(l = link_find(le16(a + 1) & 0x0fff)))
			for (int i = 0; i < GATE_LINKS && !l; i++)
				if (!links[i].used)
					l = &links[i];
		if (l) {
			l->used = 1;
			l->handle = le16(a + 1) & 0x0fff;
			l->pending = 0;
		}
		return 0;
	case 0x05:	/* Disconnection_Complete: status, handle, reason */
		if (len < 3 || a[0] || !(l = link_find(le16(a + 1) & 0x0fff)))
			return 0;
		l->used = 0;
		return 1;
	case 0x0f:	/* Command_Status: status, credits, opcode */
		if (len < 4 || !a[0])
			return 0;
		if (le16(a + 2) == OP_AUTH)
			return 2;
		if (!(b = cmd_bit(le16(a + 2))))
			return 0;
		for (int i = 0; i < GATE_LINKS; i++)
			links[i].pending &= ~b;	/* refused: that procedure never started */
		return 1;
	}
	if (!(b = evt_bit(p[1])) || len < 3 || !(l = link_find(le16(a + 1) & 0x0fff)))
		return 0;
	l->pending &= ~b;	/* completed, with any status */
	return 1;
}

/* The HAL read p (one whole packet). Clears the sniff (byte 0 bit 7) and sniff
 * subrating (byte 5 bit 1) LMP feature bits in a successful
 * Read_Local_Supported_Features or Read_Local_Extended_Features page 0 result.
 * Returns 1 when it changed p. */
static int features_recv(u8 *p, size_t n)
{
	u8 *f = 0;

	if (n < 7 || p[0] != 4 || p[1] != 0x0e || n < 3 + (size_t)p[2] || p[6])
		return 0;	/* not a successful Command_Complete */
	if (le16(p + 4) == 0x1003 && p[2] >= 12)
		f = p + 7;	/* credits, opcode, status, features[8] */
	else if (le16(p + 4) == 0x1004 && p[2] >= 14 && p[7] == 0)
		f = p + 9;	/* credits, opcode, status, page, max page, features[8] */
	if (!f || !((f[0] & 0x80) || (f[5] & 0x02)))
		return 0;
	f[0] &= (u8)~0x80;
	f[5] &= (u8)~0x02;
	return 1;
}

/* ---- the hooks: run in the HAL's threads (binder sends, fd watcher reads) ---- */
static int hci = -1;	/* the HAL's HCI socket while Bluetooth runs, else -1 */
static int gate_on, sniff_off, sniff_said;	/* set before hci, read after it */
static int efd = -1;	/* wakes a held send when a read changed a link */
static int waiting;
static char lk;

static void lock(void) { while (__atomic_test_and_set(&lk, __ATOMIC_ACQUIRE)) ; }
static void unlock(void) { __atomic_clear(&lk, __ATOMIC_RELEASE); }

static int ours(int fd) { return fd >= 0 && fd == __atomic_load_n(&hci, __ATOMIC_ACQUIRE); }

static long now_ms(void)
{
	struct atv_timespec t = { 0, 0 };

	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static void before_send(const u8 *p, size_t n)
{
	unsigned first = 0, left;
	long t0, waited;
	u64 v;
	int h;

	if (!gate_on)
		return;
	lock();
	h = gate_send(p, n, &first);
	unlock();
	if (h < 0)
		return;
	t0 = now_ms();
	__atomic_store_n(&waiting, 1, __ATOMIC_RELEASE);
	for (;;) {
		struct atv_pollfd pf = { efd, POLLIN, 0 };
		struct link *l;
		long rest;

		lock();
		l = link_find((unsigned)h);
		left = l ? l->pending : 0;
		unlock();
		waited = now_ms() - t0;
		if (!left || waited >= GATE_MAX_MS)
			break;
		rest = GATE_MAX_MS - waited;
		if (efd >= 0)
			poll(&pf, 1, (int)rest);
		else
			poll(0, 0, rest < 5 ? (int)rest : 5);
		if (efd >= 0)
			read(efd, &v, sizeof v);
	}
	__atomic_store_n(&waiting, 0, __ATOMIC_RELEASE);
	if (left)
		LOGW("authentication on link 0x%03x sent after %ld ms; still running:%s%s%s%s",
		     h, waited, NAMES(left));
	else
		LOGI("authentication on link 0x%03x held %ld ms until the controller finished:%s%s%s%s",
		     h, waited, NAMES(first));
}

static void after_read(u8 *p, size_t n)
{
	u64 one = 1;
	int c, ah;

	if (sniff_off && features_recv(p, n) && !sniff_said++)
		LOGI("sniff mode off: links stay active as on Linux (full pad audio and input rate)");
	if (!gate_on)
		return;
	lock();
	c = gate_recv(p, n);
	ah = auth_handle;
	unlock();
	if (c == 1 && efd >= 0 && __atomic_load_n(&waiting, __ATOMIC_ACQUIRE))
		write(efd, &one, sizeof one);
	if (c == 2)
		LOGW("the controller refused authentication on link 0x%03x (status 0x%02x)", ah, p[3]);
}

static ssize_t (*real_writev)(int, const struct atv_iovec *, int);
static ssize_t (*real_write)(int, const void *, size_t);
static ssize_t (*real_write_chk)(int, const void *, size_t, size_t);
static ssize_t (*real_read)(int, void *, size_t);
static ssize_t (*real_read_chk)(int, void *, size_t, size_t);

static ssize_t hook_writev(int fd, const struct atv_iovec *v, int cnt)
{
	if (ours(fd)) {
		u8 h[6];
		size_t k = 0;

		for (int i = 0; i < cnt && k < sizeof h; i++)
			for (size_t j = 0; j < v[i].iov_len && k < sizeof h; j++)
				h[k++] = ((const u8 *)v[i].iov_base)[j];
		before_send(h, k);
	}
	return real_writev(fd, v, cnt);
}

static ssize_t hook_write(int fd, const void *p, size_t n)
{
	if (ours(fd))
		before_send(p, n < 6 ? n : 6);
	return real_write(fd, p, n);
}

static ssize_t hook_write_chk(int fd, const void *p, size_t n, size_t size)
{
	if (ours(fd))
		before_send(p, n < 6 ? n : 6);
	return real_write_chk(fd, p, n, size);
}

static ssize_t hook_read(int fd, void *p, size_t n)
{
	ssize_t r = real_read(fd, p, n);

	if (r > 0 && ours(fd))
		after_read(p, (size_t)r);
	return r;
}

static ssize_t hook_read_chk(int fd, void *p, size_t n, size_t size)
{
	ssize_t r = real_read_chk(fd, p, n, size);

	if (r > 0 && ours(fd))
		after_read(p, (size_t)r);
	return r;
}

/* ---- GOT entries of the HAL executable ---- */
typedef struct { u32 p_type, p_flags; u64 p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align; } elf_phdr;
typedef struct { long d_tag; u64 d_val; } elf_dyn;
typedef struct { u64 r_offset, r_info; long r_addend; } elf_rela;
typedef struct { u32 st_name; u8 st_info, st_other; u16 st_shndx; u64 st_value, st_size; } elf_sym;
#define PT_DYNAMIC 2
#define PT_PHDR 6
#define PT_GNU_RELRO 0x6474e552
#define DT_NULL 0
#define DT_PLTRELSZ 2
#define DT_STRTAB 5
#define DT_SYMTAB 6
#define DT_JMPREL 23
#define R_X86_64_JUMP_SLOT 7

struct image { u64 bias, relro_lo, relro_hi, jmprel, jmpsz, symtab, strtab; };

static int same(const char *a, const char *b)
{
	while (*a && *a == *b)
		a++, b++;
	return *a == *b;
}

/* bionic leaves .dynamic as linked (relative to the load bias); glibc relocates
 * it in place. A PIE's bias is far above its own addresses. */
static u64 at(const struct image *m, u64 v) { return v < m->bias ? v + m->bias : v; }

static int image_read(const elf_phdr *ph, unsigned long n, struct image *m)
{
	const elf_dyn *d = 0;
	unsigned long i;
	int phdr = 0;

	*m = (struct image){ 0, 0, 0, 0, 0, 0, 0 };
	for (i = 0; ph && i < n; i++)
		if (ph[i].p_type == PT_PHDR) {
			m->bias = (u64)ph - ph[i].p_vaddr;
			phdr = 1;
		}
	if (!phdr)
		return -1;
	for (i = 0; i < n; i++) {
		if (ph[i].p_type == PT_DYNAMIC)
			d = (const elf_dyn *)(m->bias + ph[i].p_vaddr);
		if (ph[i].p_type == PT_GNU_RELRO) {
			m->relro_lo = m->bias + ph[i].p_vaddr;
			m->relro_hi = m->relro_lo + ph[i].p_memsz;
		}
	}
	for (; d && d->d_tag != DT_NULL; d++) {
		if (d->d_tag == DT_JMPREL)
			m->jmprel = at(m, d->d_val);
		if (d->d_tag == DT_PLTRELSZ)
			m->jmpsz = d->d_val;
		if (d->d_tag == DT_SYMTAB)
			m->symtab = at(m, d->d_val);
		if (d->d_tag == DT_STRTAB)
			m->strtab = at(m, d->d_val);
	}
	return m->jmprel && m->symtab && m->strtab ? 0 : -1;
}

static void **got_slot(const struct image *m, const char *name)
{
	const elf_rela *r = (const elf_rela *)m->jmprel;
	const elf_sym *sym = (const elf_sym *)m->symtab;

	for (u64 i = 0; i < m->jmpsz / sizeof *r; i++)
		if ((u32)r[i].r_info == R_X86_64_JUMP_SLOT &&
		    same((const char *)m->strtab + sym[r[i].r_info >> 32].st_name, name))
			return (void **)(m->bias + r[i].r_offset);
	return 0;
}

/* 1 when the slot points at fn (already, or now). */
static int got_hook(const struct image *m, const char *name, void *fn, void **real)
{
	void **slot = got_slot(m, name);
	u64 pg = getauxval(AT_PAGESZ), s = (u64)slot;
	void *page;

	if (!slot)
		return 0;	/* the HAL does not call it */
	if (*slot == fn)
		return 1;	/* hooked at an earlier Bluetooth start */
	pg = pg ? pg : 4096;
	page = (void *)(s & ~(pg - 1));
	__atomic_store_n(real, *slot, __ATOMIC_RELEASE);
	if (mprotect(page, pg, PROT_READ | PROT_WRITE))
		return 0;
	__atomic_store_n(slot, fn, __ATOMIC_RELEASE);
	if (s >= m->relro_lo && s < m->relro_hi)
		mprotect(page, pg, PROT_READ);
	return 1;
}

enum { H_SEND = 1, H_READ = 2 };

static int hook_all(void)
{
	struct image m;
	int got = 0;

	if (image_read((const elf_phdr *)getauxval(AT_PHDR), getauxval(AT_PHNUM), &m))
		return 0;
	if (got_hook(&m, "writev", (void *)hook_writev, (void **)&real_writev))
		got |= H_SEND;
	if (got_hook(&m, "write", (void *)hook_write, (void **)&real_write))
		got |= H_SEND;
	if (got_hook(&m, "__write_chk", (void *)hook_write_chk, (void **)&real_write_chk))
		got |= H_SEND;
	if (got_hook(&m, "read", (void *)hook_read, (void **)&real_read))
		got |= H_READ;
	if (got_hook(&m, "__read_chk", (void *)hook_read_chk, (void **)&real_read_chk))
		got |= H_READ;
	return got;
}

static void gate_attach(int fd)
{
	char g[92] = "", s[92] = "";
	int got;

	__system_property_get("persist.atv.btgate", g);
	__system_property_get("persist.atv.btsniff", s);
	gate_on = !(g[0] == '0' && !g[1]);
	sniff_off = !(s[0] == '1' && !s[1]);
	sniff_said = 0;
	if (!gate_on)
		LOGI("authentication gate off (persist.atv.btgate=0): pairing as Android sends it");
	if (!sniff_off)
		LOGI("sniff mode as Android sets it (persist.atv.btsniff=1)");
	if (!gate_on && !sniff_off)
		return;
	lock();
	links_clear();
	unlock();
	if (efd < 0)
		efd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
	got = hook_all();
	if (got != (H_SEND | H_READ)) {
		LOGE("authentication gate and sniff setting off: the HAL's HCI calls could not be hooked (%d); pairing may fail with Command_Disallowed", got);
		return;
	}
	__atomic_store_n(&hci, fd, __ATOMIC_RELEASE);
	if (gate_on)
		LOGI("authentication gate on: pairing waits until the controller has set up the link (at most %d ms)", GATE_MAX_MS);
}

static void gate_detach(void) { __atomic_store_n(&hci, -1, __ATOMIC_RELEASE); }

/* ---- the vendor library interface (AOSP bt_vendor_lib.h) ---- */
typedef struct {
	size_t size;
	int (*init)(const void *callbacks, unsigned char *local_bdaddr);
	int (*op)(int opcode, void *param);
	void (*cleanup)(void);
} bt_vendor_interface_t;
#define BT_VND_OP_USERIAL_OPEN 3
#define BT_VND_OP_USERIAL_CLOSE 4
#define BASE_LIB "/vendor/lib64/libbt-vendor.so"

static void *base;
static const bt_vendor_interface_t *base_if;

static int vnd_init(const void *callbacks, unsigned char *local_bdaddr)
{
	if (!base_if) {
		base = dlopen(BASE_LIB, RTLD_NOW);
		base_if = base ? (const bt_vendor_interface_t *)dlsym(base, "BLUETOOTH_VENDOR_LIB_INTERFACE") : 0;
	}
	if (!base_if) {
		LOGE("cannot load " BASE_LIB ": Bluetooth stays off");
		return -1;
	}
	return base_if->init(callbacks, local_bdaddr);
}

static int vnd_op(int opcode, void *param)
{
	int r;

	if (!base_if)
		return -1;
	if (opcode == BT_VND_OP_USERIAL_CLOSE)
		gate_detach();	/* before the socket closes and its number is reused */
	r = base_if->op(opcode, param);
	if (opcode == BT_VND_OP_USERIAL_OPEN && r == 1)
		gate_attach(((int *)param)[0]);
	return r;
}

static void vnd_cleanup(void)
{
	gate_detach();
	if (base_if)
		base_if->cleanup();
	if (base)
		dlclose(base);
	base = 0;
	base_if = 0;
}

EXPORT const bt_vendor_interface_t BLUETOOTH_VENDOR_LIB_INTERFACE = {
	sizeof(bt_vendor_interface_t), vnd_init, vnd_op, vnd_cleanup,
};
