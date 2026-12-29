#ifndef ATV_BOOT_LOG_H
#define ATV_BOOT_LOG_H
/* The one launcher-side boot-log emitter (b310): the single source of truth for how
 * a pre-jump log line looks. Every launcher line — native Orbis app and the GoldHEN
 * payload runner alike — is formatted here and lands in ONE file (ATV_LAUNCHER_LOG),
 * replacing the scattered kexec-prep.log / kexec-e820.log / boot-path-check.log /
 * early-boot-scratch.log / pre-jump-summary.log / handoff-armed.log writers.
 *
 * Only the FORMAT is shared here (freestanding, no clock, unit-testable). The SINK is
 * per-context, because HDD I/O under /user/app/ps4-android must respect the privilege
 * model (see atv-hdd-io.h, b208): the native app appends through its pre-opened
 * elevated fd; the runner read-modify-atomic-replaces the same file so its lines
 * survive a hard pre-/init death. Both call atv_blog_format for the line, so there is
 * exactly one place that decides the stamp and level.
 *
 * Format (ps4-linux-pro atv-log style, no wall clock before Linux): the monotonic
 * process time, then the level, then the message:
 *   [T+12.345 s] message
 *   [T+2.007 s] WARN careful
 *   [T+0.500 s] ERR boom
 * level: 'i' info (no tag), 'w' warn ("WARN "), 'e' error ("ERR "). us is
 * sceKernelGetProcessTime() in the launcher; the caller passes it so this stays pure. */
#include <stddef.h>

static inline size_t atv_blog_u(char *b, size_t cap, size_t p, unsigned long long v)
{
	char t[20];
	int i = 0;

	do {
		t[i++] = (char)('0' + (v % 10));
		v /= 10;
	} while (v && i < 20);
	while (i > 0 && p + 1 < cap)
		b[p++] = t[--i];
	return p;
}

/* Write one formatted, NUL-terminated line into b; returns its length (without the
 * NUL). Never overflows cap; a long message is truncated and the '\n' may be dropped
 * so the line always fits. */
static inline size_t atv_blog_format(char *b, size_t cap, unsigned long long us,
				     char level, const char *msg)
{
	unsigned long long s = us / 1000000ULL, ms = (us / 1000ULL) % 1000ULL;
	const char *tag = level == 'w' ? "WARN " : level == 'e' ? "ERR " : "";
	size_t p = 0;
	const char *k;

	if (cap == 0)
		return 0;
	for (k = "[T+"; *k && p + 1 < cap; k++)
		b[p++] = *k;
	p = atv_blog_u(b, cap, p, s);
	if (p + 1 < cap)
		b[p++] = '.';
	if (ms < 100 && p + 1 < cap)
		b[p++] = '0';
	if (ms < 10 && p + 1 < cap)
		b[p++] = '0';
	p = atv_blog_u(b, cap, p, ms);
	for (k = " s] "; *k && p + 1 < cap; k++)
		b[p++] = *k;
	for (k = tag; *k && p + 1 < cap; k++)
		b[p++] = *k;
	for (; *msg && p + 1 < cap; msg++)
		b[p++] = *msg;
	if (p + 1 < cap)
		b[p++] = '\n';
	b[p] = 0;
	return p;
}

#endif
