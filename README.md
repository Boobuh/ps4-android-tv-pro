# Android TV for PS4 Pro (Baikal)

**Android TV 13 running on a Baikal PS4 Pro (CUH-7216B, firmware 11.00).** As far as we know, this is the first publicly documented Android boot on a Baikal PS4 Pro. Upstream's builds reach Android on fat and Belize consoles, but give a black screen on Baikal Slims and Pros.

This is a fork of [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4), which is based on BRTDTV's Android TV x86. It keeps upstream's app, installer and Android system. It replaces the boot path (kernel, loader, boot scripts) with one that works on the Baikal southbridge. License: [MIT](LICENSE).

## Download

**[Latest release: v1.0.0 (build b295)](https://github.com/Boobuh/ps4-android-tv-pro/releases/tag/v1.0.0)**

GitHub doesn't accept files over 2 GiB, so the 3.1 GB PKG is split into two parts. Download both, join them, and check the SHA256 before installing. The release page lists the exact sizes and hashes.

```bash
# macOS / Linux
cat Android-TV-PS4-Pro-Baikal-v1.0.0.pkg.part1 Android-TV-PS4-Pro-Baikal-v1.0.0.pkg.part2 > Android-TV-PS4-Pro-Baikal-v1.0.0.pkg
shasum -a 256 Android-TV-PS4-Pro-Baikal-v1.0.0.pkg
```

```bat
:: Windows (Command Prompt)
copy /b Android-TV-PS4-Pro-Baikal-v1.0.0.pkg.part1 + Android-TV-PS4-Pro-Baikal-v1.0.0.pkg.part2 Android-TV-PS4-Pro-Baikal-v1.0.0.pkg
certutil -hashfile Android-TV-PS4-Pro-Baikal-v1.0.0.pkg SHA256
```

If the hash doesn't match, download again and don't install it.

## Requirements

| | |
|---|---|
| Console | PS4 Pro with the **Baikal** southbridge (CUH-72xx). Tested on CUH-7216B. Baikal Slims are untested. |
| Firmware | **11.00** with GoldHEN. This build only includes the 11.00 loader. |
| Storage | About 3.2 GB for the PKG, plus Android's own storage (32 GB by default) on the internal drive. |
| Network | Ethernet works out of the box. Wi-Fi comes in the next release (see below). |

## Install

1. Copy the joined PKG to the PS4 (GoldHEN FTP to `/data/pkg`, or a USB stick).
2. Install it with GoldHEN's **Package Installer**.
3. Open **Android TV** from the home screen. The PS4 shows "PS4 Android TV Booting", then Linux boot messages, then the Android TV home screen about 2–3 minutes later.

Reinstalling or updating the PKG keeps your Android apps, accounts and settings.

## What works

Every item here was checked on a real CUH-7216B.

- **Android TV 13 with the Google TV home screen.** Spotify, YouTube, Facebook, Instagram, Telegram, Viber, Discord, Chrome, Opera GX, Hill Climb Racing and more run. Phone-only apps get TV launcher tiles.
- **Full hardware:** all 8 CPU cores at about 2.1 GHz, the 36-CU Pro GPU, 6.8 GiB RAM + 1 GiB VRAM, plus 1 GiB of compressed swap (zram).
- **HDMI 1080p60 picture**, with boot logs on screen while Linux starts.
- **Ethernet** (the Baikal's own gigabit port, handed to Android).
- **Identifies as "Sony PS4 Pro Baikal"** in Android (model shown and network name), detected at boot. A standard PS4 would show "PS4".
- **Your data survives reinstalls.** Android's storage lives in its own image file on the PS4 drive, and the installer never touches it.
- **PS4 Pro branding:** clean "PS4 Pro" splash and Library icon, a "PS4 Android TV Booting" notification instead of GoldHEN's "received from 127.0.0.1", and boot progress drawn on the app screen.
- **Reboot from Android back to Orbis.**
- **For developers:** root adb ("Rooted debugging"), root SSH on demand, and uploading new PKGs to the PS4 over SSH while Android runs, without waiting for GoldHEN FTP.

## Coming next

| Feature | Status |
|---|---|
| **Wi-Fi** | **Works.** Proven live on the console 2026-12-27: Android scans and joins 2.4 and 5 GHz networks. The Marvell driver was missing one flag; a small module now sets it after boot, and Android receives the radio. Ships in the next build (b296); kernel and boot files unchanged. |
| **Bluetooth** | Root cause found. Linux inherits the Bluetooth firmware Orbis left running, and it stops answering. A reset from Linux can't cut its power (tested). The fix is a southbridge reset in the loader before Linux starts; it will be tested on its own build. |
| **TV remote (HDMI-CEC)** | Partly understood. The TV *does* send remote presses to the PS4, and the HDMI bridge receives them. But the southbridge firmware reads them first, as it does under Orbis. Next step: find how Orbis asks the southbridge for those keys. |
| HDMI after switching TV inputs | Picture doesn't come back after the TV switches away and back; reboot to recover. |
| Baikal Slim, other firmware | Untested. Reports welcome. |

## What we found along the way

The Baikal port took about 300 boot experiments. Every one is logged in [docs/BAIKAL-BOOT-EXPERIMENT-LOG.md](docs/BAIKAL-BOOT-EXPERIMENT-LOG.md). The findings that mattered most:

- **The kernel that works is neocine 5.4.247, not 6.15.** About 120 builds of the 6.15 kernel never reached Linux userspace on this console. The working kernel combines the 5.4 kernel proven by [ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro) with Android's kernel options (binder, SELinux, netfilter, quota2) and the Baikal Ethernet driver.
- **HDMI needs the EDID from the loader** (`drm.edid_firmware`); without it the screen stays black.
- **The boot payload is byte-sensitive.** A build stamp just 2 characters longer grew the payload by 32 bytes, and four builds in a row died before Linux started. Stamps are now exactly 15 characters, and the build refuses anything else.
- **The boot image (initramfs) has to stay frozen.** Changing its bytes is a lottery: smaller images died too. The working image is pinned by hash and regenerated byte-for-byte from git. New Android-side features ship on the HDD instead and are unpacked into Android at boot, so the boot image never changes.
- **Wi-Fi without a kernel rebuild:** the radio couldn't move into Android's network namespace because one flag was missing; a tiny module sets it at runtime.
- **The TV remote's CEC traffic reaches the HDMI bridge,** but the southbridge firmware drains it before Linux can read it.

Details: [what works and what doesn't](docs/BAIKAL-WHAT-WORKS.md) · [changes vs upstream](docs/FORK-CHANGES.md) · [roadmap](docs/BAIKAL-PRO-ANDROID-ROADMAP.md).

## Building from source

Requires Docker and the [OpenOrbis toolchain](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain) in `vendor/OpenOrbis`. The base Android assets come from an installed upstream PKG (`scripts/android-tv-fetch-assets.sh`).

```bash
bash scripts/atv-build-k1.sh                                      # PKG with the frozen boot image + known-good kernel
PS4_HOST=<ps4-ip> bash scripts/android-tv-upload-pkg.sh <pkg>     # FTP if Orbis is up, else SSH into Android
python3 -m pytest -q tests/unit                                   # guardrails: stamp, sizes, frozen image, overlay rules
```

Proven boot limits (sizes, stamp format, known-good kernel, frozen image hash) live in one file: [`scripts/atv-boot-limits.env`](scripts/atv-boot-limits.env). Android-side additions go in [`releases/release-1.0/hdd-overlay/`](releases/release-1.0/hdd-overlay/README.md). Modules loaded after boot are built by `scripts/atv-runtime-modules-build.sh`.

## Credits

- [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4): the app, installer and Android TV 13 build this fork is based on (itself based on BRTDTV's Android TV x86).
- [feeRnt](https://github.com/feeRnt/ps4-linux-12xx) neocine 5.4 Baikal kernel, [Gcsman110/ps4-mts-linux-driver](https://github.com/Gcsman110/ps4-mts-linux-driver) (Baikal Ethernet), [Ps3itaTeam](https://github.com/Ps3itaTeam/PS4-Linux-Loader/tree/baikal) Baikal loader, crashniels (`ps4_bridge` / display work).
- [fail0verflow](https://fail0verflow.com/blog/2018/ps4-cec/) for the PS4 southbridge and CEC research.
- [GoldHEN](https://github.com/GoldHEN/GoldHEN) and [OpenOrbis](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain).
- Linux on the same console: [Boobuh/ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro).

Contributions and console reports are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).
