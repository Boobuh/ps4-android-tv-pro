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

**Black screen right after “LINUX READY”** is **normal**: the app **closes** VideoOut so the payload can **`kexec`**. That is **not** Lineage and **not** proof the payload failed. Check `launcher.log` for `authorizing the prepared Linux handoff` then **`Startup stage=8` (post-release)** — if you only ever see **stage 7** and no Linux HDD logs, ARM/kexec or the kernel died, not BinLoader delivery. (On a fragmented console this is usually **code 12** at stage 4 — the loader never jumped; see [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md).)

**Missing bootstrap/kernel/progress** with stage 7 OK → Linux died **before** `rdinit=/init` (early kernel). The shipping Baikal kernel is **neocine 5.4.247**, not 6.15. No userspace fix can log that; need kernel UART or printk markers in the next build.

**On-TV (b218):** Orbis writes `logs/handoff-armed.log` and paints CRC **before** authorizing kexec. After authorize, refresh the loop clock (b217 unsigned wrap closed VideoOut immediately). Payload pauses ~3.5s after stage 9 for HDMI/`stage9-seen`. Linux `console=tty0` / amdgpu still need **`/init`**.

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

### UART prediction ladder (keep current — do not “fix in advance” without last line)

We **can** predict the ordered lines UART would show and what each stop means.
We **cannot** know which rung we die on without UART **or** a clean soft-reboot scratch (`ATV0`–`ATV4`).
Blindly patching a guessed rung is how the quiesce/decompress matrices got duplicated.

**Do not** re-enable builtin `earlycon`/`earlyprintk`/`0xC890E000` on `CONFIG_CMDLINE` (b188 white-LED hang before southbridge). Physical UART after a sane bring-up (or Orbis `kexec:` lines only) is the safe path.

| Last line / rung | Meaning | No-UART proxy | Status / do not re-test blindly |
| --- | --- | --- | --- |
| Before `kexec: About to relocate and jump to kernel` | Orbis/loader/GoldHEN | `launcher.log` / `kexec-prep` stage | **Ruled out** — stage **9** / state=**2** / `layout_ok=1` |
| That kexec line, then silence | Jump/thunk/page tables/`boot_params` | Scratch **ATV4** (prejump) set, never **ATV1**/ATV2 | Open — soft power only; power-cycle wipes scratch |
| `ATV early boot: extract_kernel` / decompress `putstr`, then silence | Die in compressed stub | Scratch **ATV2** only (no ATV5) | Skip tower b166–b191 **console No**; **b201** stock path still No |
| After `__decompress` OK, before enter kernel | Die between decompress and vmlinux entry | Scratch **ATV5**/**ATV6** (**b204** dual NVS+RAM mirror) | **Ruled out as proxy** — soft power wipes both mirrors (b204); need HDD `/init` or UART |
| `Linux version…` / `ATV early boot: x86_64_start_kernel`, then silence | Entered vmlinux, die very early | Scratch **ATV3** | Markers present; never confirmed on console |
| `setup_arch enter` … no `baikal bpcie_probe` | Arch/mem before Baikal PCI | `kernel-tail` if `/init` ever runs | Next class **if** UART/scratch shows this |
| `baikal bpcie_probe` … no `/init` | Southbridge/driver after printk works | HDD `kernel-tail.log` | Different fix class (not quiesce matrix) |
| Probe `ATV b20x PROBE` / HDD `bootstrap.log` | Userspace OK | FTP `bootstrap.log` + `progress.log` | Then HDMI/amdgpu only |

| Phase | Example lines | Meaning |
| --- | --- | --- |
| **Orbis kexec stub** | `kexec: Waiting for secondary CPUs...` … `kexec: About to relocate and jump to kernel` | Loader reached the real CPU jump. |
| **Linux early** | `Linux version 5.4.247-neocine-1.1-mts-android…` then `ATV early boot: setup_arch enter` | Kernel `printk` works. |
| **Markers** | `start_kernel` → `ps4 platform enter` → `baikal bpcie_probe` | Pinpoints how far the kernel got before hang. |
| **Probe userspace** | `*** ATV b201 PROBE: Linux reached /init` | `/init` ran — tty0 + HDD logs are the goal. |

`ATV early boot:` strings live in **vmlinux**, not plainly in the compressed `bzImage` — verify with `bash scripts/android-tv-kernel-verify-bzImage.sh`.

**Boot profile vs serial:** profile **1** (neocine-like) uses an embedded cmdline **without** `console=uart8250,...`. For a UART-only capture use profile **0** (`bootargs.txt`, has UART) or **5** (diag embed). Profile **1** may still show **kexec:** lines but little or no kernel text on serial.

**Scratch ritual (UART substitute):** after hang use **soft power** (not unplug) → reopen app → read `early-boot-scratch.log` / UI scratch decode. Power-cycle makes ATV* stamps unreliable (b192–b196 pulls).

Also mirrored in [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md) § UART ladder.