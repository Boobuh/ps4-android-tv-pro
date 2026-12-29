/* Clean warm-reboot GoldHEN BinLoader payload.
 *
 * Delivered to the GoldHEN BinLoader on port 9090 exactly like boot-payload.bin
 * and reboot-payload.bin. Built with the same freestanding recipe
 * (scripts/atv-build-reboot-payload.sh, which mirrors build-payload.py) and
 * linked against the libPS4 probe objects (kernel.o, module.o, ...).
 *
 * This issues sceKernelReboot(): Orbis's OWN restart path, which records a clean
 * shutdown and brings the console back up in the NORMAL system. It is NOT a raw
 * FreeBSD sys_reboot(#55): a raw sys_reboot — RB_AUTOBOOT (0) or RB_POWERCYCLE
 * (0x400000) alike — bypasses the clean-shutdown flag, so the console comes up in
 * SAFE MODE (confirmed live 2026-12-29 with source/reboot-payload.c's
 * RB_POWERCYCLE). Use reboot-payload.c when a true cold power-cycle is wanted
 * (and Safe Mode is acceptable); use THIS payload for a clean restart to the
 * normal system. It mirrors payload_warm_reboot_orbis() in boot-payload.c, the
 * path already proven on this console.
 *
 * A warm/kernel restart still re-initialises Orbis's memory allocator, so the
 * low-memory fragmentation behind the pre-/init "no free block" deaths is
 * cleared; it does not fully power-cycle the southbridge/peripherals. */
#include "kernel.h"
#include "module.h"

int _main(void)
{
	initKernel();
	int (*reboot_sys)(void) = 0;
	if (getFunctionAddressByName(libKernelHandle, "sceKernelReboot", &reboot_sys)
	    || !reboot_sys)
		return -1;
	(void)reboot_sys();
	return 0;
}
