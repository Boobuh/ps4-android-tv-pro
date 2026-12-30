# PS4 Pro Baikal — what clearly works and what clearly doesn't

Every row is backed by a console boot. Last updated 2026-12-30. Console: CUH-7216B (Baikal), FW 11.00.
Details per build: [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md). Plans: [BAIKAL-PRO-ANDROID-ROADMAP.md](BAIKAL-PRO-ANDROID-ROADMAP.md) §12.

## Status at a glance (b320, 2026-12-30)

**Works (proven today):**
- **★ DIRTY-CONSOLE BOOT (b320, live 2026-12-30) — the big one, but NON-DETERMINISTIC (~1/3):**
  Android TV booted on a fragmented/dirty Orbis for the first time ever, after a reboot + reinstall
  (no cold-clean prep) — but the SAME PKG then froze pre-`/init` on the next two attempts. On the
  forked kexec (`kexec.bin` only, kernel+initramfs frozen): **`ATV_LAND_WITHOUT_RESERVE=1`** (drop
  the code-12 refuse; stage + land at the fixed `0x6000000` with no Orbis reservation, like the
  stock loader — this part is solid, every dirty boot now reaches stage 9 and jumps) **+
  `ATV_STOCK_BAIKAL_MSI=1`** (MSI-off on Baikal funcs 0-7). MSI-off let one boot through but is NOT
  sufficient: it stops interrupts, not in-flight bus-master DMA into the unreserved gather window
  (freezes worsen the longer Orbis has been running — "sitting a while" → fail). Follow-up SHIPPED
  + PENDING test: **`ATV_STOCK_BAIKAL_DMA_OFF=1`** (clear PCI Bus-Master-Enable on funcs 0-7 before
  the gather). Payload: MSI 1,023,601 B; DMA-off 1,024,241 B. TODO: confirm DMA-off makes it
  deterministic (repeat 3×+) + clean A/B (`preinit_deaths_nondeterministic`). Details:
  [BAIKAL-PRO-KERNEL-BLOCKER.md](BAIKAL-PRO-KERNEL-BLOCKER.md) "PARTLY SOLVED (b320)".
- **Boot:** b302 booted first try after a guarded clean soft reboot. The first frame came 29.2 s after graphics start, leaving 15.8 s before the 45 s HDMI failsafe; bpfloader takes 0.25 s since `atv-console` (was 15.7 s). Checked with `scripts/atv-pull-boot-logs.sh`.
- **Relocation loader BOOTS Android (b316, live 2026-12-29):** the kernel gather no longer requires the wired fixed `0x6000000` window — when it's unavailable the loader reserves a free aligned block anywhere in low RAM and shifts the whole layout there. b313/b314/b315 proved out the mechanics but failed on the reserve (b313/b315 hung at stage 4 / code 60; b314 refused rc 12). **b316 is the first build to actually boot Android through it, first try**, from a cold start. Two fixes made it work: (1) align the gather destination to the kernel's real `min_alignment` (**2 MiB**, read from the bzImage header — relocatable=1), not the over-strict 16 MiB `kernel_alignment` that made a free ~50 MiB run 8× rarer to land; (2) **M_NOWAIT only, never M_WAITOK** — on this Orbis a 50 MiB M_WAITOK contig blocks until a watchdog fires ETIMEDOUT (field "code 60") or sits at stage 4, so the loader now takes an instantly-free block or refuses fast (control always returns, no stall). Still best from a cold, block-free start; a heavily fragmented dirty console with no 50 MiB run free anywhere will refuse fast (then hard power-off and reopen). Loader `kexec.bin` only (34,984 B); every other boot file b315 byte-for-byte.
- **No frozen screen on a dirty console (b310, live 2026-12-29):** when Orbis is too fragmented to give Linux its load window (`no free block`), the loader now **refuses before it arms the handoff** instead of jumping and gathering the kernel onto memory Orbis still owns. It returns code 12 while Orbis is still alive, the launcher shows "could not reserve Linux startup memory; your installation is preserved", and the console warm-reboots to Orbis. Confirmed over several dirty-open attempts (2026-12-29): every one reached stage 4, refused with code 12, and rebooted — **none froze** (the old `no free block` path left a black screen needing a hard power-off 7 of 8 times). It does **not** yet *boot* Android from a dirty state — that still needs a cold, block-free start, or relocating the load address off wired low memory. Mechanism: `kexec.c` reserves the gather destination `[0x6000000, dest_end)` up front (`kernel_alloc_contig_in`, M_WAITOK so Orbis reclaims the window if it can); the never-freeze guard refuses when the destination can't be held **and** the old single-block method has no free block. Because the refuse keeps Orbis (and its HDMI output) alive, the failure can be shown on the TV from the launcher's own panel.
- **The failure reason is shown on HDMI (b311, live 2026-12-29):** on a dirty-open refuse the launcher painted the reason on the TV — the user saw "reboot PS4 … not enough memory" — confirming the HDMI-shows-why path works on console. **Caveat found the same day:** b311 then warm-rebooted, which does **not** clear a fragmented Orbis, so it looped straight back into the refuse, and after the first warm reboot the display did not re-init, so the loop ran with a **black screen** until a hard power-off. **b312 fixes both the loop and a ~30 s stall:** the loader reserve now uses M_NOWAIT (no ~15 s×2 M_WAITOK stall → a dirty refuse is instant, not ~1 fps for 30 s), and a pre-ARM failure paints the reason and **stays** on it (no reboot, no loop); the panel says to restart, and a hard power-off clears the fault. A warm reboot is used only post-ARM, where Orbis is already gone. Note: Linux never actually booted on b311 (every open was dirty → stage-4 refuse); the large `dmesg.txt`/`running.log` on the HDD are stale from b308's cold boot.
- **Hard-reboot (cold power-cycle) payload (live 2026-12-29):** a tiny GoldHEN BinLoader payload (`source/reboot-payload.c`, built like `boot-payload.bin`) issues `sys_reboot(RB_POWERCYCLE)` (syscall 55, flag `0x400000`) — a real power-cycle, unlike the warm `reboot(RB_AUTOBOOT)`/`sceKernelReboot()`. Streamed to the console's `:9090` it **did power-cycle the PS4** (RAM/dirty-Orbis cleared). **Caveats:** it comes up in **Safe Mode** (a raw sys_reboot bypasses Orbis's clean-shutdown flag → treated as improper shutdown; pick "Restart PS4" in Safe Mode to reach normal mode), and the kernel took **~20–60 s** to bring the system down after the syscall (not instant — probe ≥ 90 s before judging a reboot payload). PS4 11.00 does **not** block the indirect `SYS_syscall(0)` path (libPS4's generic `syscall()` worked).
- **Clean warm-reboot payload (no Safe Mode, live 2026-12-29):** `source/warm-reboot-payload.c` issues **`sceKernelReboot()`** (resolved from libKernel after `initKernel()`, mirroring `boot-payload.c`'s `payload_warm_reboot_orbis`) — Orbis's own restart path, which records a clean shutdown. Streamed to `:9090` it restarted the console to the **NORMAL system** (GoldHEN FTP back in ~30 s), **not** Safe Mode — the fix for the raw-`sys_reboot` Safe-Mode problem above. It is a kernel restart (re-inits Orbis's allocator, clearing the low-memory fragmentation) but not a full southbridge/peripheral power-cycle; use `reboot-payload.c` (RB_POWERCYCLE) for that. Both payloads build reproducibly with `scripts/atv-build-reboot-payload.sh`. **CAVEAT — unreliable on repeat use (2026-12-29, later):** on subsequent b315/b316 shipping, most injections did NOT reboot (FTP stayed up, no down/up) and one **FROZE the console** (system hung, FTP still answering, UI locked) — the user had to force it off by holding power ~15 s. So this payload is NOT a dependable "reboot after upload" step. For a clean cold state before opening a new build, use a **manual hard power-off** (hold power ~15 s; not unplug), which is also what [[clean-state-boot-tests]] requires (no soft reboot after a live run). After a cold power-off GoldHEN/FTP/:9090 do not return on their own — the exploit/host must be re-run.
- **Android TV 13** with Google TV home and apps, adb root, SSH. Discord fixed.
- **Network:** Ethernet is the default and Wi-Fi is validated as fallback (`atv-net-status`: "network check OK (LAN first)"). Wi-Fi inside Android, power-save off, signal bars.
- **Bluetooth controller on every boot:** `atv-bt-power` power-cycles the chip (EMC) and loads fresh firmware 15.68.19.p54; hci0 ready, controller power-save off. About 5.7 s, strict order.
- **DualSense over Bluetooth:** when Android's Bluetooth is ON, a PS press reconnects the paired pad (HID connected, buttons mapped). Shown live at 19:24 and 20:16.
- **DualShock 4 as a gamepad + speaker (live 2026-12-28, overlay only):** the DS4 paired and, with the new `atv-hid-policy` overlay knob (`ignore_special_drivers=1`, no boot-file change), came up on plain hid-generic with the stock keylayout (`Vendor_054c_Product_09cc.kl`) and a `/dev/hidraw3`; the test tone was heard on the pad. Without that knob the kernel's hid-sony claimed it, failed to read its calibration over Bluetooth, and left it with no node (T28).
- **DualSense pairing, every time (b309, live 2026-12-28):** the overlay's `libbt-vendor` holds Android's authentication until the controller has finished setting up the link (the chip refused it with COMMAND_DISALLOWED, see the Bluetooth row), and turns sniff mode off so the pad's link stays fully active as on Linux. Paired from TV Settings at 03:28 on the first try; the mic rate went from 42 to 91 frames/s.
- **DualSense as an Android audio output, full chain proven live (2026-12-28):** with the HAL's output pointed at the snd-aloop loopback (`setprop hal.audio.out pcmC1D0p`, no restart — the HAL re-reads it on standby-exit), `atv-pad-audio router` drains the loopback mirror to the DualSense speaker in real time, and real Android sound (framework audio, captured peak 28006) came out the pad. The picker script `atv-audio-out` (hdmi|dualsense|hdmi,dualsense) flips the route and runs/stops the router through the one logger. `atv-pad-audio` is now a shipped overlay tool.
- **TV + DualSense at the same time, proven live (T32, 2026-12-28):** `atv-audio-out hdmi,dualsense` runs the router with the HDMI node, so it fans one Android stream out to HDMI and the pad at once. Ran **74.4 s with 0 gaps / 0 underruns** on either card, then stopped cleanly the instant the pad disconnected (no heal). Not yet audibly double-confirmed by ear — the DualSense jumped to a nearby PS5 (it was bonded there too) and the TV's CEC followed — but the fan-out ran error-free the whole time.
- **Loopback audio card** (carries Android audio to the router; pcmC1D0p → mirror pcmC1D1c proven).
- **Tools:** PKG upload (FTP or Android SSH, resumable, sha256-checked), guarded reboot to Orbis, boot-log pull plus failsafe margin, per-boot checks in the logs.

**Does NOT work yet:**
- ~~**Bluetooth does not stay on by itself after boot.**~~ **Fixed in b307** (the base image's `/vendor/brtdtv/tweaks.sh` disabled and re-enabled `com.android.bluetooth` at boot complete; experiment log b307). History: Android's stack starts fine, then about 120 ms after user 0 finishes unlocking, ActivityManager kills it ("change com.android.bluetooth"). Every restart aborts "stopping Storage Module", and Android stops retrying, so Bluetooth stays OFF until one `cmd bluetooth_manager enable` over adb. Seen on b301 try 3 and b302. Caller of the change not found yet; b303 adds diagnostics.
- **First-attempt boot from a dirty console** is **not yet reliable** — b320 made it boot but only ~1/3 (non-deterministic pre-`/init` death; see the ★ row above). `ATV_LAND_WITHOUT_RESERVE=1` solved code 12; `ATV_STOCK_BAIKAL_MSI=1` was not enough; `ATV_STOCK_BAIKAL_DMA_OFF=1` (bus-master off) shipped and is pending a field test. Original note kept for history:
- **(history) First-attempt boot from a dirty console** was not guaranteed (b301 tries 1–2; b296 try 1; b297–b299 dirty launches). Plan: the stock-loader code path as an announced boot experiment (roadmap §12.13). **b310 makes the failed attempt safe** (refuses with code 12 and warm-reboots to Orbis instead of freezing, confirmed over several dirty-open attempts 2026-12-29) — it does not make the dirty-state boot succeed. **b313/b314 are the actual dirty-state fix — relocation (2026-12-29):** the loader no longer pins the kernel to the wired `0x6000000`; when that window is occupied it relocates the gather destination to a free aligned block in low RAM and shifts the layout there (experiment log). **b313 hung at stage 4** — its relocation reserve was `M_WAITOK`, which *slept* instead of failing when no contiguous block could be formed. **b314 fixes that (M_NOWAIT, built + uploaded 2026-12-29, pending a live boot test):** it takes a free block immediately or fails fast into the b312 refuse+paint+stay path. b312's clean-boot finding — rc 12 *even cold*, because the fixed window is wired-held — is why a fixed address could never be enough. Still unproven that relocation actually *boots* (that is what b314 tests).
- **Audio picker auto at boot / in Android's own UI:** the routing engine (incl. T32 fan-out) works live, the tool is shipped, and the saved choice is now applied **at boot** by the `atv-audio-boot` init service (b309, `late_start`/`oneshot`, reads `persist.atv.audio.out`, kill switch `persist.atv.audioboot=0`) — **authored and unit-tested, pending its first clean-boot A/B**. Still not surfaced in Android's Settings sound picker (you switch it over adb with `atv-audio-out hdmi|dualsense|hdmi,dualsense`). A pad output does **not** auto-resume when the DualSense connects after boot: there is no connect hook on this platform (no property/init trigger fires on a Bluetooth HID connect) and a polling watcher would be a heal, so re-applying after a pad connects stays a manual (later Settings-UI) action. The DS4 as an output needs 48 k → 32 k, and its headphone-jack output and headset mic are not done (T29). The DualSense mic as a selectable input is still open. No rumble, light bar colour, battery level, touchpad or motion on either pad.
- **HDMI-CEC TV remote:** nothing received (b295).
- **HDMI after switching the TV to another input:** no signal until reboot.
- **Baikal Slim:** never tested.

## Timings and memory (measured on the console)

Seconds are kernel uptime unless noted. Source: b301/b302 logs (`scripts/atv-pull-boot-logs.sh`, `atv-boot-times`), 2026-12-27.

| Step | b302 (now) | b301 / older | Notes |
|---|---|---|---|
| Internal disk found → storage opened (decrypt + filesystem) | 25.4 → 36.3 s | same | ~11 s, the longest Linux-side step |
| System and userdata mounted | 36.7 s | same | |
| "Starting Android graphics" (**HDMI failsafe clock starts**) | 41.6 s | 41.5 s | the frozen start script reboots if no frame within `androidtv.hdmi_failsafe` = **45 s** of this; a second limit reboots with no frame by uptime **240 s** |
| Android init launched | 42.0 s | 42.0 s | |
| Android early-init | 44.8 s | 44.8 s | logd starts ~45.5 s, before persistent properties load |
| post-fs-data (init.rc) | 47.5 s | 47.5 s | persistent properties ready 49.1 s |
| `atv-bt-power` (exec_start, init waits) | 51.0 s, **5.7 s** | 5.7 s | chip power-cycle + fresh firmware; Wi-Fi handoff after it 0.3 s |
| `atv-console` | 57.0 s | — | quiets the HDMI kernel console |
| bpfloader (init waits) | 57.5 s, **0.25 s** | **15.7 s** (b280, b301) | 4,174 verifier lines × ~3.6 ms when fbcon draws every kernel line on HDMI; 0.25 s on b278 (no fbcon) and b302 |
| zygote | 58.2 s | 73.3–73.8 s (b301), 66.5 s (b280) | |
| surfaceflinger | 58.3 s | 74.1 s | |
| boot animation | 67.9 s | 83.0–84.2 s (b301), 76.5 s (b280) | |
| **First Android frame** | **70.84 s = 29.2 s after graphics start** | b280 79.30 s = 36.6 s; b301 try 2 none (rebooted 86.68 s); try 3 ~1 s faster than try 2 and made it | **margin to the 45 s failsafe: b302 15.8 s, b280 8.4 s, b301 ≤ 0** |
| Bluetooth stack killed by Android ("change com.android.bluetooth") | ~122 s (~120 ms after user 0 finishes unlocking) | b301 try 3: same pattern | restarts then abort in the post-boot storm |
| boot_completed | ~220 s | — | |
| Post-boot storm (Play services, media scan, dexopt) | load average 15–28 for the first ~5 min | same | the Bluetooth gd stack's stop timeout (~5 s) and start timeout (4 s) fail during it; Android gives up after 6 restarts |

Other timings: Android → Orbis reboot ~1 min to GoldHEN FTP; PKG upload (3.1 GB) over Android SSH ~1.3 MB/s while Android is in use (~40 min, resumable); kernel console drawing ~3.6 ms per line at 240x67.

Memory: 6.83 GiB RAM for Linux/Android + 1 GiB VRAM (`vram.txt`); 1 GiB zram swap; Android log buffers 4 MiB × 4 from b303 (≤ 16 MiB); 8 Jaguar cores ~2.09 GHz. DRAM timings (CAS latency etc.) were never measured.

## Known-good builds

| Build | Why it is the reference |
|---|---|
| **b281** (`1.1-b281-quota2`) | First Android TV that runs: K1 5.4 kernel `141d73b9` + `xt_quota2` + b265 cmdline + stock-parity loader. Initramfs 10,204,968 B, payload 1,024,241 B. |
| **b287** (`1.1-b287-quota2`) | Same boot files, built on this account with a 15-char stamp. |
| **b289** (`1.1-b289-repack`) | This account's initramfs repack (10,204,784 B) — repacking itself is fine. |
| **b302** (`1.1-b302-silent`) | b281-line boot files (frozen initramfs 4d51e2c4, payload 1,024,241 B) + HDD overlay. Booted first try, failsafe margin 15.8 s, Bluetooth controller step and network checks OK. |
| **b316** (`1.1-b316-align2`) | **First Android boot through the relocation loader** (2026-12-29): gather-dest aligned to the kernel's real 2 MiB `min_alignment` (not 16 MiB), M_WAITOK removed. Needs a clean cold state. |
| **b317** (`1.1-b317-harden`) | **Current carried known-good:** boot files byte-identical to b316, + audit and 9 relocation unit tests. b318 (decouple) and b319 (init_size shrink) are experiments on top. The per-build authority is [BAIKAL-BOOT-EXPERIMENT-LOG.md](BAIKAL-BOOT-EXPERIMENT-LOG.md). |

## Clearly works (proven on the console)

| What | Proof |
|---|---|
| Android TV 13 boots on Baikal Pro, Google TV home, apps (Spotify, Facebook, Instagram, Telegram, Viber, Discord, Chrome, Opera GX, Hill Climb) | b281, b287, b289 |
| HDMI output via EDID from the ATV loader (`drm.edid_firmware=edid/my_edid.bin`) | b274 first success; b273 without it = black |
| Ethernet (macvlan → Android `eth0`) | b281 |
| Root over adb ("Rooted debugging") + dropbear SSH on demand (`scripts/ps4-android-ssh.sh`) | b281/b287/b289 |
| Wi-Fi inside Android (no kernel rebuild): `atv_wifi_netns.ko` sets `WIPHY_FLAG_NETNS_OK` on the live mwifiex wiphy, then `nsenter --net=/dev/atv-host-netns iw phy#N set netns 1` + rename to `wlan0` → Android Wi-Fi on, scan sees 2.4 + 5 GHz networks. Overlay: `system/bin/atv-wifi-handoff.sh` + `atv-wifi-handoff.rc` (post-fs-data) | b295 live 2026-12-27; ships in b296 |
| PKG upload while Android runs: root SSH mounts the open Orbis user partition (`/dev/block/dm-0`, UFS2) and writes `data/pkg` with sha256 verify — `scripts/android-tv-upload-pkg.sh` (auto: FTP if Orbis is up, else SSH) | b295 uploaded 2026-12-27 |
| Reboot from Android back to Orbis: `adb root` then `adb shell reboot` (Android init shutdown) → Orbis + GoldHEN FTP up ~1 min later. `svc power reboot` over SSH is ignored. Unmount anything mounted from the Orbis drive first. 2nd test (b295, after live CEC/Wi-Fi experiments: `ps4-cec` deadlocked + mwifiex card reset) showed amdgpu `clock recovery failed` on screen during shutdown and Orbis took ~3–4 min instead of ~1 → never soft-reboot after leaving a stuck driver loaded | b294/b295, 2026-12-27 |
| TV shortcut tiles for phone apps (`apps/tv-shims`, real icon/wordmark) | installed 2026-12-26/27 |
| Phone apps upright + wide (`wm set-ignore-orientation-request true`, `set-letterbox-style --aspectRatio 1.01`) — live setting | 2026-12-26 |
| Telegram tablet layout via global density 280 — live setting | 2026-12-27 |
| Discord (ARM, React Native) starts: it ships `extractNativeLibs=false` and loads with SoLoader, which under ARM translation searches only `<apk>!/lib/x86` and the empty `lib/arm` → crash `couldn't find DSO to load: libreactnative.so`. Fix: `scripts/android-tv-extract-native-libs.sh com.discord` unpacks the ARM libraries into `lib/arm` (re-run after every Discord update) | 2026-12-27 |
| ZRAM swap 1 GiB — live setting | 2026-12-26 |
| All 8 CPU cores ~2.09 GHz, 36 CU GPU configured, 6.83 GiB RAM + 1 GiB VRAM | measured 2026-12-26 |
| Reinstalling/updating the PKG keeps all Android apps and settings (`data.img` untouched) | code + tests; every reinstall since b281 |
| Repacking the initramfs on this account (same content) | b289 |
| Bluetooth controller + DualSense pairing (Android stack still needs one manual enable after boot, see Status) | **WORKS (live, 2026-12-27 on b299, no boot-file change):** power-cycle the Marvell 88W8897 through the EMC from Linux (`atv-wlanbt-power cycle`: ICC major 5 minor 0, OFF=2 then ON=3 — the kernel's own `resetBtWlan()` sends only ON and says "Turn off is done from linux-loader"), then re-enumerate the card (`echo 1 > /sys/kernel/debug/mwifiex/mlan0/reset`) → mwifiex downloads fresh firmware (15.68.19.p54 instead of Orbis 15.130.11.p32), btmrvl starts without `module_cfg_cmd(f1) failed`, hci0 setup completes (real address, ACL MTU 1021); then reset Android's Bluetooth stack (it had used up its retries) + `cmd bluetooth_manager enable` → `state: ON`, hci0 UP RUNNING; re-run `atv-wifi-handoff.sh` + enable Wi-Fi → Wi-Fi and Bluetooth both up. `/dev/icc` must be created in Android (`mknod /dev/icc c 73 0`). debugfs `hci_version` never appears on this kernel, so readiness = `atv-hci info` (host netns) shows a non-zero address. Rebinding fn2 alone does not help (proven: still Orbis FW). **Pairing (root cause corrected 2026-12-28):** the Marvell 88W8897 answers Authentication_Requested with COMMAND_DISALLOWED while Read_Remote_Version (0x041D), Read_Remote_Supported_Features (0x041B), Read_Clock_Offset (0x041F) or Change_Connection_Packet_Type (0x040F) is still pending on that link, and Android 13 sends authentication about 19 ms after Connection_Complete (`BTM_DELAY_AUTH_MS` 0, compiled in), so a bond succeeded or failed by timing. Earlier note, wrong: "power-save off fixes pairing". `psmode=0` stays (the b299 bond worked by chance), but bonds failed with it too (2026-12-28 02:42). Fix (b309, overlay only): `/system/lib64/libbt-vendor.so` wraps the base `/vendor/lib64/libbt-vendor.so` (the linker searches /system/lib64 first). It hooks the HAL's HCI write/read and holds an authentication until those four commands finish on its link (at most 1000 ms, then it is sent anyway with a warning). It also clears the sniff and sniff-subrating bits in the controller's feature reports, so Android never sniffs the pad: its link stays active as on Linux (mic 91 instead of 42 frames/s). Kill switches: `persist.atv.btgate=0`, `persist.atv.btsniff=1`. Unit tests replay the failed pairing's HCI order (`tests/unit/test_bt_vendor_gate.py`). The pad binds to hid-generic (5.4 has no hid-playstation) and Android's `Vendor_054c_Product_0ce6_Version_0100.kl` maps it correctly (Cross = select, Circle = back); no rumble, light bar, battery, touchpad or motion yet. **Automated in b301, strict order, no heal:** `atv-bt-power.sh` runs with `exec_start` at post-fs-data (power-cycle, card reset, power-save off; 5 s live), then `exec_start atv-wifi-handoff`, then the framework starts, so Android's Bluetooth stack never sees a half-reset controller. **b301 boot (try 3): the controller step worked, but Android's Bluetooth stack crashed in the busy first minutes after boot and stayed OFF until it was switched on once by hand (experiment log, b301). Open: make it come up on its own.** b302: same again. Android killed the working stack ~120 ms after user 0 unlocked ("change com.android.bluetooth"), and every restart aborted at "stopping Storage Module". b303 adds diagnostics; b304 logs which saved Bluetooth component changed. |

## Clearly does NOT work (proven on the console)

Proven limits (sizes, stamp format, known-good kernel) live in one file: `scripts/atv-boot-limits.env`.

| What | Proof | Rule / guard |
|---|---|---|
| Build stamp longer than 15 chars (payload grows past 1,024,241 B) | b283–b286 die pre-/init; b287 same content with 15 chars boots | `atv_build_stamp_guard` + payload ceiling |
| Initramfs larger than 10,204,968 B — even comment-only padding | b288 (10,205,144 B) and b290 (10,209,584 B) die pre-/init; boundary: loader `dest_end` between `0x91db798` (boots) and `0x91db848` (dies) | `atv_size_ceiling_guard` |
| TV remote over HDMI-CEC, receive-only (b295, 2026-12-27) | `cec.ko` + `ps4-cec.ko` load after boot, `/dev/cec0` appears; while the user pressed TV-remote buttons the MN864729 RX FIFO (SMBus 0x3d reg 0x62) stayed 0 and no ICC event arrived. linux-pro `ps4-cec` soft-NACK (`tx_mode=0`) calls `cec_transmit_attempt_done` inside `adap_transmit` → self-deadlock on `adap->lock` (claiming a logical address hangs in D state until reboot; ICC unaffected) | fix the driver (complete soft-NACK from a work item); RX path found 2026-12-27: TV traffic **does** reach the bridge — read-only CQ watch (`atv-icc-cq-peek`, 1 Hz) while the user pressed the remote: CQ `0x8061` (last FIFO byte) changed `45/08/0a/02/09/44`, CQ `0x806a` pulsed `0x09` per message, `0x8062` (count) stayed 0 → the EMC (Orbis `cec_task`) drains the FIFO under Linux and forwards nothing to the APU (no ICC event). Next: find the ICC request Orbis uses to receive CEC keys from the EMC |
| Rebuilt K1 kernel with mwifiex patch (b283/b284) | died pre-/init — but those builds also had long stamps (confounded) | retest only with 15-char stamp + size checks |
| HDMI after switching the TV to another input | no signal; `input keyevent SLEEP/WAKEUP` and `stop; start` make it worse | recovery = full reboot (T18) |
| Changed initramfs at 10,192,032 B (b291 trim + identity + zram scripts) | b292 (5/2 s countdown) **and b293 (12/8 s)** died pre-/init → countdown ruled out; a *smaller* initramfs also dies | size ceiling alone is not sufficient (see "Initramfs rule" below) |
| b294 changed initramfs (identity + zram + `uname -r` module paths) | boots: Model "PS4 Pro Baikal" (Sony), 1 GiB zram on, Pixel fingerprint kept | candidate frozen image (more features than b281) |
| Splash / Library icon "PS4 Pro" lockup (b295) | fixed: old logo erased with a gradient-matched fill (no ghost), thin strokes lifted after downscale, scrub keeps the Pro box rim and rounded corners | `artwork/build-pro-branding.py` |
| WhatsApp primary registration on the PS4 | logs out the iPhone (one primary per number) | use "Link as companion device" |
| `grep` on `/dev/kmsg` in init scripts | never reaches EOF → froze /init (b274) | unit test |
| `docker run` heredoc without `-i` / without `DEBIAN_FRONTEND=noninteractive` | build silently did nothing | unit test |

## Open (not yet proven either way)

- Root cause of the size ceiling (loader/kexec/kernel layout near `dest_end` ≈ `0x91db800`; KASLR is off).
- Unified logger (T11) — not implemented; it needs initramfs room first.
- Boot-time cuts (T19), boot-only update PKG (T21), faster builds (T20), Pro/standard branding auto-detect.
- Any Baikal **Slim** — nothing tested on a Slim yet.


## Guardrails (2026-12-27, after b296 try 1)

b296 try 1 died before /init with boot files byte-identical to b295. It was launched right after a soft reboot from an Android session where live experiments had left `ps4-cec` deadlocked and the Marvell card reset. The same bytes booted on the next launch, after a full power-off. **Console state survives a soft reboot and is a boot factor.**

| Rule | Enforced by |
|---|---|
| Reboot Android only with `scripts/ps4-android-reboot.sh`. It unmounts the Orbis drive and **refuses** while experiment traces exist: `cec`/`ps4_cec` loaded, an `atv-*` helper stuck in D state, a Wi-Fi/BT card reset this session, or the `/dev/atv-dirty` marker. Refused → full power-off (hold the power button) | script + `test_reboot_guard_checks`, `test_only_the_reboot_script_reboots_android` |
| Live experiment tools mark the session: `atv-icc-cq-peek` and `atv-cec-remote` write `/dev/atv-dirty` (tmpfs, cleared every boot) | `test_experiment_tools_mark_session_dirty`, `test_dirty_marker_is_on_tmpfs_not_data` |
| A boot verdict counts only from a clean start. Every experiment-log row states what preceded the launch | experiment log |
| Nothing experimental loads at boot: no CEC/ICC drivers or tools in the HDD overlay until proven | `test_overlay_ships_no_experimental_drivers` |
| Secret scan only via `scripts/atv-secret-scan.sh` (C-locale text mode + positive control; ugrep went silent on a diff with a binary) | `test_secret_scan_*` |
| Lint only via `scripts/atv-lint.sh` (shellcheck -S warning + ruff with `ruff.toml`, images pinned by digest, positive controls; only the frozen `runtime/` initramfs sources are skipped) — must be clean before every push | `test_one_lint_gate_pinned_with_controls` |
| Every built PKG is kept in `build/pkg-archive` (the release step empties `build/android-tv-dist`) | `test_build_k1_keeps_every_pkg` |

## Initramfs rule (2026-12-27, b292/b293 investigation)

**Booting depends on the exact initramfs bytes and the exact payload size, not on a size ceiling.**
On the K1 kernel these initramfs files have booted: 10,191,400 B (b294), 10,204,460 B (b279/b280), 10,204,784 B (b289), 10,204,968 B (b281/b287).
Larger ones died (b288, b290), and so did a smaller one (b292/b293, 10,192,032 B). b286 had b281's exact initramfs and `dest_end`, but a payload 32 B bigger, and it died.

Ruled out by evidence (b292/b293):
- Handoff countdown: b293 used 12/8 s and died like b292.
- Compression: `atv-initramfs-drop.py` uses the same xz settings as `repack-runtime.py`.
- Content: compared with b281, only 4 entries (6.15 modules) were removed and 3 scripts changed. No hard links, same entry order. None of that runs before fbcon.
- Loader: `ramdisk_size` is exactly firmware cpio + initramfs, so there is no trailing garbage. Staging windows never overlap the gather destinations, and `layout_ok=1`.

**Root cause still unknown, but the design gap is clear.** ps4-linux-pro (docs/PS4-INITRAMFS.md there) keeps its initramfs as RAM-only boot code that rarely changes, and puts the real system on the HDD. Ours packs the changing Android runtime *inside* the initramfs: 124 entries, 28 MB expanded, of which `opt/androidtv-ps4/` is 32 files (3.4 MB: bootanimation.zip 2.2 MB, binder-devices, props, rc files, scripts), plus `androidtv-ps4-start`. Every Android tweak changes the initramfs bytes, so every build re-rolls the boot lottery.

**Fix (planned, T23):** freeze the initramfs. Make one last change to it, a stage-2 hook: after the HDD unlocks, run `$installation/runtime/androidtv-ps4-start` and read assets from `$installation/runtime/` when they exist; otherwise fall back to the built-in copies. From then on the PKG installs runtime changes to the HDD and the initramfs stays byte-identical. Only kernel, loader or stage-1 changes would touch boot bytes again.

**Implemented (b295):** the initramfs is frozen at **b294's bytes** (sha `4d51e2c4…`, 10,191,400 B). b294 boots, and its start script already sets Model "PS4 Pro Baikal" (Sony) and 1 GiB zram. The image regenerates byte-for-byte from `releases/release-1.0/runtime` (repack + `atv-initramfs-drop.py`), so the source in git is exactly what boots. Pin: `ATV_FROZEN_INITRD_SHA256` in `scripts/atv-boot-limits.env`; `scripts/atv-build-k1.sh` refuses anything else. Future Android-side additions go in `releases/release-1.0/hdd-overlay/system/` (shipped inside `ndk-translation.tar.gz`, which the installer now syncs in MINIMAL mode). The overlay is empty for now, so nothing duplicates the start script.

**HDMI first (T22):** Baikal shows no pixels until amdgpu → fbcon (~13 s), so a death before that is invisible. The pinned K1 kernel already has `CONFIG_X86_SYSFB`, `FB_SIMPLE` and `FB_VESA`. If the loader passes the Orbis framebuffer that is still scanning out in `screen_info`, simplefb would show kernel text from about 1 s. This is a loader change and needs its own boot test.
