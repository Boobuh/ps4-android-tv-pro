# Baikal boot logging (debug black HDMI / white LED)

## After every failed launch (PS4 back on Orbis, GoldHEN FTP on)

```bash
export PS4_HOST=10.0.1.23
bash scripts/android-tv-console-check-all-logs.sh
# same pull + tabular manifest: scripts/android-tv-console-pull-deep.sh
# Share screenshots (plain JPEG): user/av_contents/photo/NPXS20001/ATVX13001/<shard>/YYYYMMDD_HHMMSS_*.jpg
bash scripts/android-tv-console-pull-screenshots.sh
# or: swift tools/ps4-android-tv-console.swift pull --full
```

| File | Meaning |
| --- | --- |
| `launcher.log` | **Always** — Orbis side (stage 7, payload, build id, “Linux never wrote its logs”) |
| `kexec-prep.log` | **b154+** — written on Orbis **before** CPU jump (`vram_mb`, `initrd_addr_max`, Gladius flag) — no serial needed |
| `bootstrap.log` | **Init ran** — one line + cmdline |
| `kernel.log` | Full `dmesg` if init ran |
| `kernel-tail.log` | Filtered Baikal/amdgpu/ICC/`ATV early boot` lines |
| `progress.log` | Android setup script started |

**Black screen right after “LINUX READY”** is **normal**: the app **closes** VideoOut so the payload can **`kexec`**. That is **not** Lineage and **not** proof the payload failed. Check `launcher.log` for `authorizing the prepared Linux handoff` then **`Startup stage=8` (post-release)** — if you only ever see **stage 7** and no Linux HDD logs, ARM/kexec or the **6.15 kernel** died, not BinLoader delivery.

**Missing bootstrap/kernel/progress** with stage 7 OK → Linux died **before** `rdinit=/init` (early 6.15 kernel). No userspace fix can log that; need kernel UART or printk markers in the next build.

**On-TV (b146+):** Before the display goes black, the app shows build id, boot profile, last run summary, and a **5 s** handoff countdown with the same hints as `launcher.log`. Linux/kernel text still needs UART or a working kernel HDMI path after handoff.

**Full reinstall vs fast update:** If opening the app jumps to boot in seconds, HDD state survived (`/user/app/ps4-android/ready`). Wipe with `bash scripts/android-tv-console-wipe-install.sh --yes`, reinstall PKG, open app — expect long setup. Every launch still **syncs boot files** from the package (messages like “Updating boot file…” or “Boot file current…”).

## Build **b137-log** (when shipped)

- Kernel **`0002m`**: `ATV early boot:` markers in `ps4.c` + `bpcie_probe` (shows how far printk got in `kernel-tail.log`).
- **`pstore`/ramoops** + larger printk buffer (survives on **panic reboot into Linux** — less useful if you land on Orbis only).
- Initramfs: richer `kernel-tail.log`, repeated HDD sync attempts.

## Serial (optional, best for pre-init)

**b188+:** built-in `CONFIG_CMDLINE` must **not** include `earlycon` / `earlyprintk` / `0xC890E000` (white-LED hang before southbridge). Physical UART is optional after `/init` only.

1. USB–UART adapter 3.3 V (FTDI / CP2102), **9600 8N1**.
2. Baikal southbridge UART — same MMIO as neocine/ps4-linux (`0xC890E000`); pinout is board-specific (Pro service diagrams / meerzulee PS4 Linux notes).
3. Launch Android TV once, capture from **power on through hang**.

### UART text to expect (same port, 9600 8N1)

| Phase | Example lines | Meaning |
| --- | --- | --- |
| **Orbis kexec stub** | `kexec: Waiting for secondary CPUs...` … `kexec: About to relocate and jump to kernel` | Loader reached the real CPU jump; if this is the **last** output, the bug is **Linux entry** (thunk/page tables/boot params), not GoldHEN. |
| **Linux early** | `Linux version 6.15.4-androidtv-ps4-aeolia+` then `ATV early boot: setup_arch enter` | Kernel `printk` works. |
| **Markers** | `start_kernel` → `ps4 platform enter` → `baikal bpcie_probe` | Pinpoints how far 6.15 got before hang. |

`ATV early boot:` strings live in **vmlinux**, not plainly in the compressed `bzImage` — verify with `bash scripts/android-tv-kernel-verify-bzImage.sh`.

**Boot profile vs serial:** profile **1** (neocine-like) uses an embedded cmdline **without** `console=uart8250,...`. For a UART-only capture use profile **0** (`bootargs.txt`, has UART) or **5** (diag embed). Profile **1** may still show **kexec:** lines but little or no kernel text on serial.

If you see **kexec jump** but **no** `Linux version` / `ATV early boot:`, treat as **pre-`setup_arch` death** (kexec/entry/e820/MTRR). If you see **setup_arch** but not **bpcie_probe**, the failure is between arch setup and Baikal PCI probe.