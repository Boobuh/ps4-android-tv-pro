/* Hard-reboot (cold power-cycle) GoldHEN BinLoader payload.
 *
 * Delivered to the GoldHEN BinLoader on port 9090 (the console's 9090, or
 * 127.0.0.1:9090 on-console), exactly like boot-payload.bin. Built with the
 * same freestanding recipe (see scripts/atv-build-reboot-payload.sh, which
 * mirrors build-payload.py) and linked against the libPS4 probe objects.
 *
 * The existing reboot path (source/ps4-orbis-reboot.c and the payload's
 * payload_warm_reboot_orbis) is a WARM reboot: reboot(RB_AUTOBOOT) /
 * sceKernelReboot(). A warm reboot does not cut power, so it leaves the
 * fragmented ("dirty") low memory that makes the next Android TV launch die
 * before /init (the "no free block" / stage-0 death). This payload instead
 * issues sys_reboot(RB_POWERCYCLE): a true cold power-cycle through the
 * syscon, which clears that state so the next launch sees a block-free Orbis.
 *
 * GoldHEN runs BinLoader payloads with the same privilege the native
 * boot-payload uses for kexec, so the reboot syscall is permitted. No kernel
 * RW or firmware offsets are needed: this is a plain FreeBSD sys_reboot. */
#include "syscall.h"

#define RB_POWERCYCLE 0x400000  /* "power cycle if possible" (sys/reboot.h) */

/* DIRECT FreeBSD sys_reboot (#55): the number goes straight into rax. libPS4's
 * generic syscall() instead uses the INDIRECT SYS_syscall(0) path (it zeroes
 * rax), which PS4 kernels commonly block — so a direct trap is used here. The
 * SYSCALL macro emits "mov rax,55; jmp syscall_macro"; the howto arg stays in
 * rdi, giving sys_reboot(howto). */
int ps4_sys_reboot(int howto);
SYSCALL(ps4_sys_reboot, 55)

int _main(void)
{
	/* "Power cycle if possible": if the platform cannot power-cycle the
	 * kernel falls back to a normal reboot. If the call is refused it simply
	 * returns and nothing happens (BinLoader isolates the payload) — then a
	 * manual hold-power off is the fallback, not a silent warm reboot. */
	ps4_sys_reboot(RB_POWERCYCLE);
	return 0;
}
