# Baikal Pro (CUH-7216B) — kernel blocker (not profiles)

**Experiment history (builds b151–b162, FTP outcomes):** [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md).

## Proven on FTP (b151+)

| Layer | Status |
|-------|--------|
| GoldHEN / payload | OK |
| `kexec_load` / CRC / `e820_entries=19` | OK (`launcher.log` **Kexec layout:** lines) |
| Stage 7 display release | OK |
| Linux **`bootstrap.log`** | **Never appears** |

Failure is **after** the kexec jump, **before** `rdinit=/init`. Rotating **boot profile** does not fix the core bug — see b151 on **profile 1** with neocine cmdline: still no Linux logs.

## Root cause (b152): initramfs above `initrd_addr_max`

Kexec places the Android initramfs at **`~0x86MB`** (`launcher.log` **Kexec layout:** `initrd_pa=0x8600000`). Stock **6.15** `bzImage-baikal` had **`initrd_addr_max ≈ 0x03000000` (48MB)** in its setup header. The kernel then **disables or crashes on initrd** before `/init` — no `bootstrap.log`.

**Fix (b152–b157):** post-process `bzImage-baikal` (`atv-bzimage-initrd-max.py`), kexec header clamp, inject `ps4_high_initrd_ok()` in `arch/x86/mm/initrd.c`, payload abort if `initrd_pa > initrd_addr_max`. Full matrix: [KERNEL-BOOT-FAILURE-MODES.md](KERNEL-BOOT-FAILURE-MODES.md).

**Fix (b153):** Ship **`vram.txt` = 4096** on Pro and try **4G VRAM first** on boot profile 0 (b152 still used 1024 first → bad e820/MTRR). Align package `bootargs.txt` with ps4-linux Baikal neocine path.

## Working reference on the same console

**PS4 Linux (neocine 5.4)** boots. **Android TV (6.15.4 + Android initramfs)** does not. Android cannot swap in the 5.4 kernel without a full Android kernel/module stack rebuild.

## Engineering track (kernel-only)

1. **6.15 Baikal + Gladius** — v60 display/southbridge slices validated on **Slim**; **Pro `0x9924`** still unconfirmed upstream.
2. **Early boot** — diag markers (`ATV early boot: start_kernel`, `setup_arch`, `bpcie_probe`) are in the shipped image; we need them on HDD via `bootstrap.log` (requires reaching `/init`) or UART.
3. **Loader `prepare_boot_params` e820** — same algorithm family as [ps4-kexec `linux_boot.c`](https://github.com/fail0verflow/ps4-kexec/blob/master/linux_boot.c) plus ATV `initrd_addr_max` clamp and low-initrd layout. **Unlikely sole cause** while `layout_ok=1` and neocine boots on the same box; still compare `kexec-e820.log` to **ps4-linux-baikal** when available. See **Kexec vs kernel** in [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md).
4. **No more profile sweeps** until `bootstrap.log` exists once.

## Console policy

Do **not** relaunch Android TV for “profile 2 / 3 / …” tests. **b160+** maps the kexec initrd at ~0x86MB in both `reserve_initrd()` and **`relocate_initrd()`** (avoids *Copy RAMDISK failed* when pfn mapping is not ready). **b158–b159** only patched `reserve_initrd`.