# What this fork changes compared to upstream

**Upstream:** [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4) (`main`, compared at `0bd4367`, 2026-11-25).
**This fork:** `Boobuh/ps4-android-tv-pro`, which targets the **PS4 Pro with the Baikal southbridge** (CUH-72xx, tested on CUH-7216B, FW 11.00).
**Snapshot:** 2026-12-27. **Diff against upstream:** 271 files changed, about +33,200 / −660 lines. Upstream's app, installer and release layout are kept. Most of the fork's work is in the kernel, the loader, boot diagnostics and build tooling.

> **Upstream baseline:** Android TV on PS4 Linux 6.15.4. Upstream lists all models as supported, but development testing was on a fat CUH-1102A (Aeolia), and failure logs are written to a USB stick.
> **Result in this fork:** Android TV boots and runs on a Baikal PS4 Pro. Spotify, Facebook, Instagram and other apps work over Ethernet. The 6.15 kernel never reached `/init` on this console in about 120 builds. The working path uses the **neocine 5.4.247** kernel instead.

> **Public status (checked 2026-12-27):** this appears to be the **first publicly documented Android TV boot on a Baikal PS4 Pro**. Upstream's hardware notes say the Baikal port "hasn't been run on a Baikal here yet", and the reports there say no Slim, Pro or Baikal console has reached Android ([HARDWARE.md](https://github.com/odiecay/android-tv-ps4/blob/main/docs/HARDWARE.md), [issue #89 CUH-7216B](https://github.com/odiecay/android-tv-ps4/issues/89), [issue #125](https://github.com/odiecay/android-tv-ps4/issues/125)). Other Baikal work is Linux-only ([feeRnt ps4-linux-12xx](https://github.com/feeRnt/ps4-linux-12xx), [Ps3itaTeam loader](https://github.com/Ps3itaTeam/PS4-Linux-Loader/tree/baikal)). Caveat: private or unsearchable work (Discord, upstream's unreleased Android 16 build) can't be ruled out.

---

## 1. Outcome by build

| Build | What changed | Result on Baikal Pro |
|---|---|---|
| b151–b272 | 6.15 crashniels kernel with the Baikal patch stack (0002a…0002r), many loader quiesce variants | Never reached `/init` (white LED or self power-off) |
| b273 | **K1-0:** neocine 5.4 kernel with Android kernel options | Self power-off, no logs |
| **b274** | b273 with the proven **b265 command line**, including `drm.edid_firmware=edid/my_edid.bin` | **First success:** HDMI Linux output and `/init` on the Android stack |
| b276–b280 | init log-hang fix, network kernel options, pinned config, crash-loop breaker, stock-parity loader | Boot animation, but `system_server` crash-looped |
| **b281** | `xt_quota2` built into the kernel | **Android TV boots and runs** (the current working build) |
| b283 | Bluetooth chip reset + Wi-Fi namespace kernel patch + SSH/ZRAM/orientation boot services | **Does not boot** (dies before `/init`, no HDMI) |
| b284 | b283 minus the chip reset | **Does not boot** |
| b285 | b284 with the original b281 kernel (only `androidtv-ps4.rc` + launcher stamp differ from b281) | **Does not boot** |
| b281 re-test | unchanged known-good | **Boots** (right after b285) — the rc/launcher difference breaks boot; every file matters |
| b286 | b281 kernel + b281 initramfs byte-exact, only the launcher stamp differs (26 chars) | **Does not boot** |
| — | **Root cause:** build stamps longer than b281's 15 chars grew the boot payload (+32 B) and broke boot. A b281-stamp rebuild here is byte-identical to b281. The build now refuses stamps that are not exactly 15 chars. | **Confirmed:** b287 boots |
| b288–b316 | clean-cold-boot Android confirmed (b316, first); dirty/fragmented console hit **code 12** — the loader could not reserve one ~38.5 MB contiguous block for the kernel | **Boots cold; code 12 on dirty** |
| b318/b320 | attacked code 12: decouple kernel/initrd blocks, then `ATV_LAND_WITHOUT_RESERVE` (gather into a fixed **unreserved** 0x6000000 window) + MSI-off funcs 0-7 | **Booted dirty ONCE, then froze repeatedly** (non-deterministic pre-/init) |
| — | **Root-cause discovery (2026-12-30):** the dirty wall is the **reservation model, not the quiesce**. The stock ps4-linux-loader (boots dirty every time) reserves only the **~9 MB compressed image + initramfs** and lets the **relocatable** kernel decompress its 38.46 MB `init_size` workspace into free e820 RAM **after** the jump (Orbis dead → all low RAM is one free region). Our fork reserved/gathered the full 38.46 MB `init_size` at a fixed window **while Orbis was alive and fragmented**. Full evidence in [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md) "ROOT-CAUSE DISCOVERY (2026-12-30)". | **Hypothesis (source+header grounded)** |
| b320 (reserve-small port) | **Port the stock model:** reserve only the ~9 MB compressed image + the ~13.5 MB initramfs as Orbis-reserved (DMA-free) blocks; hand off with a correct e820 + `ramdisk_image`; jump and let the relocatable kernel decompress `init_size` into the now-free RAM itself. **Delete** the fixed 0x6000000 window, the `init_size` reservation and `ATV_LAND_WITHOUT_RESERVE`. Expected to clear code 12 **and** the non-determinism together, because the only thing reserved while Orbis is alive is small and Orbis-placed. | **Building / on-console A/B pending** |

Per-build details and evidence are in [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md). Open goals are in [BAIKAL-PRO-ANDROID-ROADMAP.md](BAIKAL-PRO-ANDROID-ROADMAP.md) §12.

---

## 2. Kernel

| Change | Where | Why |
|---|---|---|
| **K1 kernel: neocine 5.4.247 (`-neocine-1.1-mts-android`)** | `scripts/android-tv-kernel-neocine-android-build.sh` | This is the only kernel family that reaches `/init` and HDMI on this console (the same base as the ps4-linux-pro Arch setup). It is built from feeRnt `v5.4.247__neocine-1.1` plus the `ps4_gbe` Ethernet driver. |
| Android kernel options | same script | Adds binder/binderfs, ASHMEM/ION/memfd, quota, cpusets, veth, iptables/owner/idletimer/bpf, SELinux, squashfs, uinput and IKCONFIG. amdgpu stays built in. |
| **`xt_quota2` ported to 5.4, built in** | `releases/release-1.0/kernel/baikal/xt_quota2/` | Android 13's `netd` needs it for its bandwidth alert. Without it, `system_server` died about every 5 s (b280). |
| Pinned-config gate | build script (`ATV_NEOCINE_PIN=1`) | A build fails if its config drifts from the pinned base. b277 lost HDMI after drift (MEDIA/CEC on, USB-net off). |
| **`mwifiex` namespace patch** | build script, b283 | Adds `WIPHY_FLAG_NETNS_OK` and drops `PS_ON_BY_DEFAULT`, so the Marvell Wi-Fi radio can move into Android's namespace and power-save no longer hangs the firmware. |
| 6.15 Baikal patch stack (0002a–0002r) and config fragments | `releases/release-1.0/kernel/baikal/`, `kernel/*.fragment` | Display v60/ps4_bridge, xHCI, ICC, initrd high-mem and the EMC-calibration skip (0002r). Kept for reference; it did not boot on the Pro. |
| Boot profile **android-pro-54** | `kernel/baikal/boot-profile.android-pro-54.json`, `bootargs.baikal-54.txt`, `vram.baikal-pro-54.txt` | The proven ATV-loader command line (**must keep** `drm.edid_firmware=edid/my_edid.bin`, because the loader injects the TV's real EDID there), VRAM 1024. The asserts block known-bad tokens. |
| Post-boot kernel modules (CEC receive-only, Wi-Fi netns flag) | `scripts/atv-runtime-modules-build.sh` | Builds `cec.ko`, linux-pro `ps4-cec.ko` and `atv_wifi_netns.ko` for the frozen K1 kernel; loaded after boot, no bzImage or initramfs change. See roadmap T1/T15. |

## 3. Loader (kexec payload)

Changed upstream files: `loader-source/linux/ps4-kexec-common/{kexec.c,linux_boot.c,linux_boot.h,linux_thunk.S,boot-control.h,boot-validation.h,uart.c,kexec.ld}`, `magic.h`, `build-kexec.py`.

- **Baikal quiesce modes:** G2 (`configure_vram` only) and stock parity (IOMMU off, VRAM and GPU soft reset, as in the linux-1024mb loader, b280+). Switches live in `source/build-id.h` and are mirrored into the loader's compiler flags. They are part of the build cache key, so a flipped switch can't ship a stale loader.
- **Allocation and placement:** the kernel and initrd are loaded in pieces (no single contiguous block needed), the initrd is placed high, and the e820 layout is validated and logged before the jump.
- **Boot verify:** CRCs of bzImage, initramfs, bootargs and VRAM are checked against the package. The launcher writes HDD logs and an HDMI snapshot *before* handing over.
- **b283: `ATV_WLANBT_RESET`** (default **0**): would run `kern.wlanbt(0x2)` before the jump in minimal mode so Linux loads fresh Marvell firmware. Shipped only in b283, which did not boot; kept as an off-by-default switch.

## 4. Launcher and installer (Orbis side)

Changed: `source/{boot-payload.c,boot-stage.c,display-ready.c,display-release.h,image-copy.c,install-prebuilt.c,installer-ui.c,installer-ui.h,launch-protocol.h,build-id.h}`. Added: `atv-hdd-io.*`, `boot-install-verify.*`, `boot-profile-*.h`, `ps4-orbis-reboot.*`.

- **HDD-only logging:** everything goes to `/user/app/ps4-android/logs/` on the internal drive (`launcher.log`, `kexec-prep.log`, `boot-verify-crc.log`, `bootstrap.log`, `kernel.log`…), readable over GoldHEN FTP. No USB stick is needed. See [PS4-HDD-ONLY.md](PS4-HDD-ONLY.md).
- **Build stamping:** `ATV_BUILD_ID` goes into the logs and is passed to Linux as `androidtv.boot_id`, and the SFO `APP_VER` increases with each build, so it's always clear which build ran.
- **Boot profiles:** package bootargs and VRAM are selected per profile and asserted at build time.

## 5. Linux runtime (initramfs and Android start)

Changed: `runtime/init`, `runtime/usr/sbin/androidtv-ps4-start` (and its copy `opt/androidtv-ps4/autoboot.sh`), `android-child.sh`, `androidtv-ps4.rc`, `manifest.json`.

| Change | Why |
|---|---|
| Early HDD log sync from `/init` (`bootstrap.log`, `kernel.log`, `.txt` snapshots) | Gives Linux-side evidence even when HDMI is dark |
| **No `grep … /dev/kmsg`** (now `dmesg \| grep`) | `/dev/kmsg` never reaches EOF. That hang stopped b274 right after "Early logs" |
| `DM_DISABLE_UDEV=1`, `timeout` around cryptsetup/mount, no concurrent log loops | No udev in the initramfs; the HDD step can never block the Android start |
| amdgpu built-in guard | Don't insmod the 6.15 `amdgpu.ko` into the 5.4 kernel |
| HDMI failsafe (`androidtv.hdmi_failsafe=45`) | Reboots if there's no GPU or picture, instead of hanging forever |
| `xt_quota2` insmod made non-fatal | The 6.15 module aborted the `set -eu` start script on 5.4 |
| Crash-loop breaker, longer first-boot wait (b279/b281) | Survive a slow first start on the PS4 HDD |
| Boot services in `androidtv-ps4.rc`: `atv_sshd` (root SSH :22), `atv_zram` (1 GiB swap), `atv_orient` (upright phone apps, letterbox 1.01) | **Reverted for now:** shipped together in b283–b285, which did not boot. To be re-added one per build after the b286 A/B. Until then they are set by hand over SSH. |

## 6. Apps and device integration

| Change | Where |
|---|---|
| **TV shortcut apps** for phone-only apps (Facebook, Instagram): small leanback-launcher apps with a banner that start the real app, so no third-party launcher is needed and the target APK is untouched | `apps/tv-shims/` (`build.sh`, `targets.tsv`) |
| Banners use the app's **real icon** (rendered on the console by `fetch-icons.sh` via `getApplicationIcon`) and its **real wordmark** (cropped from the app's own UI by `crop_wordmark.py`). The logos are not committed (`tools/tv-shims/` is gitignored) | `apps/tv-shims/` |
| Root over adb plus a static, Android-patched **dropbear** SSH server and a helper that connects or restarts it | `scripts/ps4-android-ssh.sh` (key in `tools/ssh/`, gitignored) |

## 7. Build and dev tooling

- **One-command builds:** `scripts/android-tv-build-live.sh {kernel|release|all}`, `android-tv-docker-release.sh` (Docker on macOS), and profile-aware kernel selection (`ATV_BOOT_PROFILE=android-pro-54` ships the K1 kernel).
- **Console tools:** log pulls (`android-tv-console-check-all-logs.sh`, `…-pull-deep.sh`), boot verify, boot-profile switching, screenshot pulls, and a PKG upload over FTP (or SSH to the PS4 HDD).
- **macOS setup:** Docker CLI, Homebrew/gh/ripgrep installers, and an Ubuntu build image.
- **Tests:** `releases/release-1.0/atv_lib/` (kexec, payload, repack and kernel-stamp helpers) plus unit tests in `tests/unit/` (`scripts/run-unit-tests.sh`).
- **Shared-machine helpers:** `scripts/fix-shared-permissions.sh` makes the repos writable across macOS accounts while keeping SSH keys owner-only.

## 8. Knowledge base

- [BAIKAL-WHAT-WORKS.md](BAIKAL-WHAT-WORKS.md): what clearly works and what clearly doesn't, each row tied to a console boot.

- [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md): every build, what it tested and what the console showed.
- [BAIKAL-PRO-ANDROID-ROADMAP.md](BAIKAL-PRO-ANDROID-ROADMAP.md): verdicts, the false-negative audit and the next goals (T1–T16: CEC remote, RAM/APU, Bluetooth, Wi-Fi, device identity, unified logger…).
- `BAIKAL-REMAINING-TEST-MATRIX.json`, `BAIKAL-QUIESCE-MATRIX.json`, [BAIKAL-CLEARLY-BREAKS.md](BAIKAL-CLEARLY-BREAKS.md), [LINUX-PRO-TRANSFER.md](LINUX-PRO-TRANSFER.md), [BUILD-LOG-FIXES.md](BUILD-LOG-FIXES.md).
- **graphify graph:** `graphify-out/graph.json` (code graph) plus experiment findings from `docs/graph-discoveries.json`, merged by `scripts/graph-add-discoveries.py`. Each finding links to the files it concerns. Example: `graphify explain "ATV loader needs drm.edid_firmware=edid/my_edid.bin" --graph graphify-out/graph.json`.

## 9. Lessons worth porting upstream

1. **Baikal Pro works on 5.4, not on 6.15**, in our tests. Use the neocine 5.4.247 kernel with Android options and `xt_quota2`.
2. **Keep `drm.edid_firmware=edid/my_edid.bin` with the ATV loader.** It supplies the TV's real EDID. Dropping it (b273) gave no HDMI.
3. **Never `grep` `/dev/kmsg` in init scripts.** It blocks forever.
4. **The Marvell 88W8897 (Pro) needs the `wlanbt` reset before the jump,** or Bluetooth fails with `module_cfg_cmd(f1) failed`. `mwifiex` needs `WIPHY_FLAG_NETNS_OK` to hand Wi-Fi to Android.
5. **Keep `ATV_BUILD_ID` exactly 15 characters** (`1.1-bNNN-xxxxxx`). Longer stamps grew the bundled payload and every such build died before `/init` on the Baikal Pro.
6. **`docker run` with a heredoc script needs `-i` and `DEBIAN_FRONTEND=noninteractive`.** Otherwise the script silently does nothing, or `apt` eats it.

## 10. Status of this snapshot

- **Committed and pushed:** everything through **b280** (`908c267` on `main`: K1 network options, pinned kernel, crash-loop breaker and the stock-GPU-reset loader).
- **Note:** b283–b285 are committed for the record but **do not boot**; the known-good build is b281.
- **In the working tree, not yet committed:** **b281** from another session (`xt_quota2`, boot-complete wait, crash-loop breaker refinements), and this session's **b283** work (`mwifiex` patch, `ATV_WLANBT_RESET`, boot services, `apps/tv-shims/`, CEC module script, roadmap T11–T16, this document). Commit these once that session is finished.
- **Not in git on purpose:** `tools/` downloads (adb, scrcpy, apkeep, SSH key, shim keystore, app icons and wordmarks) and all `build/` output.
