# Baikal Pro — what clearly breaks

Living ban-list. Do **not** re-ship these as sole axes without new evidence.

## Working reference (ps4-linux-pro) — 2026-12-17

Same console boots Arch desktop. Ported to ATV as **b271**:

| Piece | Proven value |
| --- | --- |
| Kernel | `5.4.247-neocine-1.1-mts` (`ps4_gbe` LAN) |
| Bootargs | `acpi=noirq clocksource=tsc amdgpu.dpm=0 video=HDMI-A-1:1920x1080@60` + anim quiet bits — **no** `drm.edid_firmware` |
| Loader | `linux-1024mb`: IOMMU off + VRAM + softreset (ATV `ATV_MINIMAL_STOCK_BAIKAL`) |

**Never:** `acpi=off` / `pci=noacpi` / forced `drm.edid_firmware=…` (blanks HDMI).

| Break | Build | Symptom | Why banned |
| --- | --- | --- | --- |
| Softreset **without** IOMMU under MINIMAL | G1 b238 | pre-/init | Incomplete vs stock |
| SDMA halt / Orbis GPU MMIO | b258/b261/b262 | pre-/init | Hang class |
| `pci=biosirq` / `amdgpu.msi=0` | b256/b257 | pre-/init or cik_ih -22 | IRQ cmdline |
| `amdgpu.aspm=0` alone / cg+pg | b263/b264 | -110 or pre-/init | No sole fix |
| Android 6.15 Lineage return | b266 | pre-/init | Wrong family |
| `ip_block_mask` skip cik_sdma | b268 | pre-/init | Regressed `/init` |
| ATV `my_edid` / forced EDID firmware | ATV R2 / linux-pro NEVER-BREAK | blank HDMI | Drop; linux-pro bans it |
| `amdgpu.dpm=0` **alone** on dirty G2 | b259 | sdma -110 | OK **inside** full linux-pro cmdline (b271) |

## Closest working

| Build | Result |
| --- | --- |
| **ps4-linux-pro** | Arch desktop Yes (2026-12-17) |
| **b265** | HDMI+Arch Yes (clean GPU; G2+runpm0) |
| b267 | `/init` Yes; HDMI No (sdma -110) |
| b268–b269 | pre-/init after dirty streak |

**Shipping:** **b271** = linux-pro bootargs + neocine-mts + Nazky + stock-parity loader.

## BEST KNOWN-GOOD — b280 (2026-12-23) — start every new build from this

**Result on console:** Linux kernel logs on HDMI, then the **Android boot animation** (first ever on this Baikal Pro). Setup-screen/boot-complete outcome still to be recorded.

| Component | Value |
|---|---|
| Build ID / SFO | `1.1-b280-stock-gpu-reset` / 01.90 |
| Kernel | `5.4.247-neocine-1.1-mts-android` built with `ATV_NEOCINE_PIN=1` from `kernel/baikal/config-neocine-1.1-mts-android.b273` + netd/cgroup set (gate: 145 added, 0 violations) |
| Loader | `ATV_MINIMAL_STOCK_BAIKAL 1` — stock parity quiesce: IOMMU off (`0xfc000018 &= ~1`) + VRAM reset + GPU softreset; clears the dirty-GPU state (`ring sdma0 test failed (-110)`) that a menu power-off does not |
| Runtime | b279 runtime: non-fatal dummy0 / macvlan hand-off + crash-loop breaker (4 non-SIGKILL crashes in 60 s → `ctl.stop` the chain, `crash-loop.log`) |
| Profile | `android-pro-54`, VRAM 1024 |
| Cmdline | `panic=0 console=tty0 consoleblank=0 net.ifnames=0 rdinit=/init enforcing=0 video=HDMI-A-1:1920x1080@60 drm.edid_firmware=edid/my_edid.bin fbcon=nodefer loglevel=7 ignore_loglevel amdgpu.runpm=0 androidboot.selinux=permissive androidtv.failsafe=1 androidtv.kernel_logs=1 androidtv.hdmi_failsafe=45` |

Archived (gitignored) in `build/neocine-android/known-good/`:

| File | sha256 |
|---|---|
| `bzImage-b278-net-pinned` | `b3443fc5f1d156888827d7bab4abe5d0ac3a26ca71fec13a92ecdca7592c28ea` |
| `initramfs-b280.cpio.xz` | `46cc55ab091f81c36d17e0f14ebd38e9b6c105f9403145fbbd55889052a4f909` |
| `kexec-b280-1352.bin` | `065b3d6394268c20472b7478aa34ff68ef9a6824b47010d0c29bab0b9e19631e` |
| `Android-TV-b280-best.pkg` (3,121,283,072 B) | `31e8c73eb181f59dea7caa8d67e5208bee312c1c834ac09b3243c22b4f8e598b` |

**Rules:** change one thing at a time against b280; diff the cmdline, kernel config and loader flags against this table before shipping; if a new build regresses, reinstall `Android-TV-b280-best.pkg` to get back to a known picture.

## K1 Android stack (5.4 neocine-mts-android) — scoreboard 2026-12-23

### Clearly works (proven on console with logs)

| Piece | Proof |
| --- | --- |
| Orbis side: GoldHEN PKG install, payload, kexec stage 9, `layout_ok=1`, boot-folder refresh + verify 5/5 | every run b273–b277 |
| K1-0 kernel `5.4.247-neocine-1.1-mts-android` (b273 build) reaches `/init` with HDMI text | b274, b276 (×3) |
| ATV cmdline = b265 args + Android tokens, **with `drm.edid_firmware=edid/my_edid.bin`** (loader writes the TV's real EDID) | b274/b276; b273 without it = no HDMI |
| G2 loader, VRAM 1024 | b274/b276 |
| amdgpu builtin on Gladius `0x9924`, fbcon on HDMI | b274 photo, b276 |
| HDD p27 unlock (IV offset 111669149696), `/user` UFS mount, HDD log writes | b276 |
| `early_hdd_logs` with `dmesg \| grep` (not `grep /dev/kmsg`) and `DM_DISABLE_UDEV=1` | b276 |
| Android storage: 32 GiB `data.img` create + e2fsck, `system.sfs` + userdata mounts | b276 |
| Mesa Pro raster patch + gralloc hash checks; binderfs + selinuxfs mounts in `android-child.sh` | b276 |
| `ps4_gbe` builtin binds `eth0`; Marvell SDIO `mwifiex_sdio`/`btmrvl_sdio` bind | b276 hardware.txt |
| **Android init + services start** on the b278 kernel (pinned b273 config + net set): `android-child.sh` completes, init runs `class_start hal/main`, bpfloader, netd, zygote; `eth0` link up | b278 (2026-12-23) |
| Kernel built from the pinned b273 config with the gate (`ATV_NEOCINE_PIN=1`) | b278 |

### Ruled out (checked, not the cause)

| Idea | Why ruled out |
| --- | --- |
| GPU dirty as the cause of **b277** | Arch booted normally right after b277 — but note b278 (after Arch) **did** hit sdma0 -110, so GPU state flips between runs |
| Kernel decompress overlapping the initramfs | b277 init_size 38.4 MiB → ends `0x8670000` < initrd `0x8800000` |
| Cmdline change | b277/b278 `bootargs.txt` byte-identical to b276 |
| Loader kernel-size limit (~9 MiB) | staging uses ≤2 MiB pieces, bounded copy table, 128 MB cap |
| Stale boot files on HDD | post-refresh boot verify 5/5 for b277; HDD `bzImage-baikal` == local build |

### Clearly breaks / not working

| Break | Build | Evidence |
| --- | --- | --- |
| Dropping `drm.edid_firmware=edid/my_edid.bin` on the ATV loader | b273 | no HDMI, self power-off. (The linux-pro "never forced EDID" rule is about a *fixed* EDID file on the Arch loader; on the ATV loader the file is the TV's real EDID and is **required**.) |
| `grep … /dev/kmsg` in `/init` | b274, b275 | never hits EOF → hang after HDD `.txt` copy |
| K1-0 (b273 build) has **no `CONFIG_DUMMY` / `CONFIG_MACVLAN`, no `NF_CONNTRACK`/`NF_NAT`** | b276 | `ip link add dummy0 type dummy` → "Unknown device type" → Android init never starts, SETUP FAILED at 47.8 s |
| 6.15 `.ko` modules on 5.4 (`psx_mts_net.ko`, `xt_quota2.ko`) | b273–b277 | `invalid module format` (harmless now: non-fatal; `ps4_gbe` builtin) |
| **b277 kernel rebuild** (net set + kconfig drift: USB-net + `MII` off, `MEDIA_SUPPORT`/CEC on) | b277 | no HDMI from launch, `/init` never logged; Arch booted normally right after → GPU fine |
| b278 on a dirty GPU (run after Arch) | b278 | `ring sdma0 test failed (-110)` → amdgpu fatal → no fb/HDMI, surfaceflinger SIGABRT loop. **Kernel and Android are fine** (see "Clearly works") |
