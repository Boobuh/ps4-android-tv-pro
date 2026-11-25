# Android TV on Baikal PS4 Pro — fix track

**Console:** Baikal southbridge (`0x30201`), FW **11.00**, **Gladius** GPU (Pro).  
**PKG:** Android TV **1.1-b132** (`ATVX13001`).  
**Symptom:** Stage 7 handoff OK, then black HDMI, **white power LED** (frozen), no `progress.log` / `kernel.log` — Linux dies before initramfs logs. **Recovery:** [`PS4-WHITE-LIGHT-RECOVERY.md`](PS4-WHITE-LIGHT-RECOVERY.md) (7s power button). **Prevention:** `panic=20`, patch `0002j` (`icc_reboot` on Baikal), sync early HDD logs in `runtime/init`.

**This repo’s fix track:** Baikal **`CONFIG_CMDLINE`** aligned with **psxitarch** / **PS4 Linux** (`pci=nocrs intremap=off iommu=off`, `video=HDMI-A-1:1920x1080@60D`, `drm.edid_firmware=edid/1920x1080.bin`, `fbcon=nodefer`, `console=uart8250,mmio32,0xC890E000,9600n8`, early console), **crashniels `0002e` full `ps4_bridge` v60** (not the probe stub), other **v60 display** slices + ACPI SCI, **`crashniels-slices-v8` southbridge MSI** (`bpcie_config_msi`) + **`0002l` ICC STATUS poll** (meerzulee v19 — neocine 5.4 / Slim HDMI path; without it Baikal ICC waits forever on MSIs that never fire), **EDID** in initramfs (`runtime-additions.json`), full rebuild with live progress: `./scripts/android-tv-build-live.sh` (or `./scripts/android-tv-full-baikal-release.sh`). **Faster iteration:** [`docs/BUILD-SPEED.md`](BUILD-SPEED.md).

**Kernel cache (no reclone every build):** `build/android-tv-kernel/deps/crashniels-linux` on disk; object dir `build/android-tv-kernel/build-out` for incremental `make`. Optional `ATV_KERNEL_FETCH=1` to pull branch tip; `ATV_KERNEL_RECLONE=1` only if the tree is corrupt.

This is **not** a GoldHEN or BinLoader bug. It is the **Baikal kernel + Pro GPU** path shipping in b132, which upstream still lists as **untested on Baikal Pro** ([HARDWARE.md](https://github.com/odiecay/android-tv-ps4/blob/main/docs/HARDWARE.md)).

## Why PS4 Linux works but Android TV does not

| Stack | Kernel | Loader | Your Pro |
| --- | --- | --- | --- |
| **PS4 Linux** (this repo) | feeRnt **5.4.247-neocine** (`bzImage` ~9.8 MiB) | `linux-1024mb.bin` / internal `/data/linux/boot/` | Rescue shell + internal install **works** |
| **Android TV** | **6.15.4** `bzImage-baikal` (~12.3 MiB) + Android initramfs | **960 689 B** flat payload → BinLoader **9090** | Handoff OK, **no Linux logs** |

**b140-vram:** Working PS4 Linux on the same Pro uses **`vram.txt` = 4096**; Android TV shipped **2048** and the GoldHEN payload **ignored** `vram.txt` (hardcoded `pack_kexec_args(2048, …)`). Wrong VRAM breaks kexec **e820 / MTRR / framebuffer** setup before the kernel runs. Fix: read `vram.txt` in `boot-payload.c` and ship **4096** for Pro (`kernel/baikal/vram.baikal-pro.txt`).

**b153-baikal-pro-4g:** Ship **`vram.txt` = 4096**; profile 0 tries **4G VRAM first**; package **`bootargs.txt`** matches ps4-linux Baikal neocine (`pci=nocrs`, `video=`, `edid`, `rdinit=/init`). Same **6.15 v60** kernel as b152 (`initrd_addr_max` patched). PKG on FTP as `Android-TV-baikal-kernel.pkg`.

**b141-fallback:** Six automatic **boot profiles** (VRAM + cmdline combinations, including neocine-like and minimal paths). After a silent Linux failure, the next launch advances `boot/boot-profile.txt`; within one launch, `kexec_load` retries alternate VRAM sizes. See [`BOOT-FALLBACK.md`](BOOT-FALLBACK.md).

**b151-neocine-cmdline:** Built-in `CONFIG_CMDLINE` no longer uses `panic=20` / `softlockup_panic=1` / `nomodeset` / `modprobe.blacklist=amdgpu` (those turned early oops/lockups into instant death before `bootstrap.log`). Defaults now match **ps4-linux-pro** `downloads/ps4-linux-baikal/bootargs.txt` (`panic=0`, `video=HDMI-A-1:…`, `drm.edid_firmware=edid/1920x1080.bin`, `fbcon=nodefer`). Launcher logs **kexec e820/layout** on FTP before handoff.

Android’s runtime (quota modules, Mesa, Android 13) **requires** the 6.15 `initramfs.cpio.xz` shipped with the app. You cannot “drop in” the neocine 5.4 kernel without rebuilding the whole Android TV kernel + module set.

## What must change (real fix)

1. **Kernel:** Rebuild `bzImage-baikal` from [android-tv-ps4](https://github.com/odiecay/android-tv-ps4) `releases/release-1.0/kernel/baikal/` patches, plus **Baikal Pro + Gladius** bring-up (Slim v60 HDMI fixes are not enough for Pro — see `kernel/baikal/README.md` status).
2. **Payload:** The GoldHEN runner **CRC-checks** the kernel on disk against constants baked into the **960 689 B** payload (`boot-payload.c`). Replacing only `bzImage-baikal` over FTP **fails** unless the payload’s CRC constants are rebuilt.
3. **Delivery:** Rebuild launcher + payload (`build-release.py`) → install a **new PKG** (or upstream release).

Source of truth: this repo root (`releases/release-1.0/`, `scripts/`).

## Mac / console workflow

```bash
export PS4_HOST=10.0.1.23   # discover if unsure (see below)

swift tools/ps4-android-tv-console.swift status
swift tools/ps4-android-tv-console.swift pull
```

Build kernel (needs **Linux x86_64** host — Docker or CI; see `docs/BUILD.md`):

```bash
./scripts/android-tv-kernel-baikal-build.sh
```

After a new `bzImage-baikal` exists, run `scripts/android-tv-docker-release.sh` (or `build-release.py` on Linux). **PkgTool.Core** needs **OpenSSL 1.1** (`libssl.so.1.1`); Ubuntu 24.04 only has OpenSSL 3 — the release script runs `scripts/android-tv-install-libssl11-docker.sh` inside the container to avoid `No usable version of libssl was found`. Packaging-only: `scripts/android-tv-docker-pkg-only.sh` (uses `openorbisofficial/toolchain:latest`, or `ATV_PKG_UBUNTU=1` with the libssl helper).

Install PKG on PS4, **one** test launch with FTP on, then `pull` again.

**Logs / storage:** **Internal HDD only** for install, Android, and logs — see [`docs/PS4-HDD-ONLY.md`](PS4-HDD-ONLY.md). Diagnostics at `ftp://<PS4>:2121/user/app/ps4-android/logs/` (`launcher.log`, `progress.log`, `kernel.log`, `hardware.txt`). **No USB stick** — this fork removes the upstream USB export loop and updates the launch screen text accordingly. Rebuild the PKG after changing `releases/release-1.0/runtime/.../androidtv-ps4-start` (`scripts/android-tv-repack-initramfs.sh` runs automatically in `android-tv-docker-release.sh`).

## Evidence to attach upstream

[Console report](https://github.com/odiecay/android-tv-ps4/issues/new?template=console-report.yml): Baikal Pro, 11.00, b132, full payload, stage 7, **no** Linux-side logs. Reference [issue #2](https://github.com/odiecay/android-tv-ps4/issues/2) (CUH-7216B Baikal Pro black screen).

## Do not retry endlessly

Each failed launch is the same early-kernel hang. Use FTP `launcher.log` only after deliberate test builds, not daily toggles.