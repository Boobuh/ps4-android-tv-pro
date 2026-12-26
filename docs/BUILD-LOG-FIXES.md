# Build log errors → fixes (this fork)

| Log symptom | Cause | Fix |
|-------------|--------|-----|
| `debconf: delaying package configuration, since apt-utils is not installed` | Plain `ubuntu:24.04` container | `bash scripts/macos-docker-ubuntu-build-image.sh` → `android-tv-build:24.04-v4` |
| `AssertionError: PS4_13_52` | Strict kexec SHA pin vs gcc 13 blobs | Pin `60e9cac4…` in `build-kexec.py` / `build-payload.py`; strict only with `ATV_KEXEC_STRICT_CONFIRMED=1` |
| `No usable version of libssl was found` / PkgTool `SIGABRT` | .NET PkgTool needs **libssl 1.1** on Ubuntu 24.04 | Baked into **v4** image + `android-tv-install-libssl11-docker.sh` fallback |
| `mkdir /work/build: file exists` (Docker) | `build/` was a **symlink** to ps4-linux-pro | `android-tv-link-linux-pro-shared.sh` now links only `build/android-tv-*` subdirs |
| `fatal: detected dubious ownership` | `/Users/Shared` ownership | `export PATH="$REPO/tools/bin:$PATH"` then `git status` |
| `apic.h:341 struct msi_msg` / `calibrate.c` parens | Kernel gaps on crashniels | Patch `0002f` (apic + calibrate only; **no** `linux/msi.h` in `asm/irqdomain.h`) |
| `arch_msi_msg_*` conflicting types in `early-quirks.c` | `0002f` included `<linux/msi.h>` in `asm/irqdomain.h` before `asm/msi.h` | Drop irqdomain hunk from `0002f` |
| `ps4-bpcie-icc` / `apcie_*` missing prototypes, `ps4-apcie` dbg formats | crashniels WIP drivers | Patch `0002m` (headers + formats, `__maybe_unused` WIP) |
| `.config: DRM_AMDGPU_CIK=m` invalid | Kconfig allows `y`/off only with `DRM_AMDGPU=m` | `CONFIG_DRM_AMDGPU_CIK=y` in `kernel/config` + fragment |
| `irqdomain.h: pci_msi_domain_write_msg` / `bpcie_init_usb` u32 MMIO / `ps4-apcie` `%08x` BAR | crashniels WIP types | Patch `0002i` |
| `.config: override: CMDLINE_BOOL` / `DRM_AMDGPU` / `PSTORE` | Base `kernel/config` disagrees with fragments | Align `releases/release-1.0/kernel/config` (`=m`, `CMDLINE_BOOL=y`, `PSTORE=y`) |
| Installer ETA/speed wrong (huge MiB/s, ~0 min) | Lifetime average + verify memcmp counted as copy | `image-copy.c`: progress only on writes; `installer-ui.c`: EMA, 256 KiB samples, reset per phase |
| `.config: override: reassigning to symbol CMDLINE_BOOL` | Fragment duplicated kconfig keys | Merge in `android-tv-kernel-baikal-build.sh` (no duplicate BOOL) |
| `ld: linux_thunk.o: missing .note.GNU-stack` | Assembly note missing | `linux_thunk.S` + `-Wa,--noexecstack` / `-Wl,--no-warn-rwx-segments` for kexec |
| `ld: RWX permissions` on kexec/boot-payload | Intentional PIE loaders | Harmless; linker warned suppressed where supported |
| `ld: section .bss type changed to PROGBITS` | `BYTE(0)`/`LONG` pad after NOBITS `.bss` for raw BIN | Fold `.bss` into already-PROGBITS `.data` in `helpers/linker.x` + `kexec.ld` |
| White LED after b187 (earlycon dropped from `bootargs` only) | x86 **appends** `CONFIG_CMDLINE` → `earlycon=uart8250,…0xC890E000` still ran | **b188:** strip earlycon/earlyprintk from `baikal-cmdline.fragment` + profile UART macros; build rejects reintroduction |
| White LED after b188 (no earlycon in cmdline) | kexec `uart.c` used **Baikal** UART `@0xC890E000` in `cpu_quiesce_gate` (fail0verflow uses Aeolia only); `state=2` is set **before** jump | **b189:** Baikal uart_* no-op; restore GPU softreset+udelay; stop Baikal HPET; `console=null` + `video=…@60D` |
| White LED after b189 | b189 **zeroed Baikal HPET** at `BAR2+0x109000`; tihmstar Baikal kexec leaves that **commented out** (MMIO hang risk) | **b190:** remove Baikal HPET poke; keep uart no-op + GPU softreset |
| White LED after b190 | HPET-alone not the cause; b186 **restored** platform quirks (b185 skip never console-tested); b189 used fail0verflow softreset vs tihmstar/eeply | **b191:** keep quirks skipped on kexec; restore eeply GPU softreset |
| White LED after b191 | Quirks-skip + eeply insufficient; hang still pre-`/init` | **b192:** `acpi=off` + early-boot scratch ATV1/2/3 + soft autoreboot |
| White LED after b192 | stage=11 + scratch≠ATV* → hang in quiesce GPU/VRAM MMIO before thunk | **b193:** skip Baikal configure_vram/softreset/pins; stamp ATV0 |
| White LED after b193 | kexec OK, scratch garbage (power-cycle); GPU-skip insufficient | **b194:** skip Baikal MSI+GPU; ATV0 after halt; ATV4 prejump |
| White LED after b194 | kexec OK; MSI+GPU skip insufficient | **b195:** skip Baikal IOMMU poke too (last quiesce MMIO) |
| White LED after b218 (Orbis stage9 OK) | handoff validated; death still pre-`/init`; `parse_mem_encrypt` never clean A/B on minimal | **b219:** skip `parse_mem_encrypt` alone on kexec |
| White LED after b219 | D1 No — mem_encrypt skip alone not the hang; still pre-`/init` | **b220 / D2:** true stock decompress (`ATV_TRUE_STOCK_DECOMPRESS=1`, strip b205–b219) |
| White LED after b220 | D2 No — stock vs isolate decompress same death | **b221 / H1:** skip `x86_early_init_platform_quirks` alone on stock head64 |
| White LED after b221 | H1 No — quirks on/off same pre-`/init` death | **b222 / L1:** after ATV4 skip `lretq`; `kern_reboot` (pre- vs post-jump discriminator) |
| White LED after b222 L1 dry-run | L1 No — still brick without jump; hang in gate prep | **b223 / L2:** skip loader `setup_mtrr()` alone; restore normal jump |
| White LED after b223 L2-MTRR | MTRR skip alone not the hang | **b224 / L2:** skip Orbis current-CR3 identity PDP rewrite alone |
| White LED after b224 L2-ident | Orbis-ident skip alone not the hang | **b225 / L2:** skip page0 EBDA `memset` alone |
| `ipt_ECN.c` / `xt_CONNMARK` / dirty git after `reset --hard` on Mac | **Case-insensitive** `/Users/Shared` kernel git tree | Docker: **`ATV_KERNEL_DOCKER_TREE=1`** (default) — clone+build under `/var/tmp` in container |
| `corrupt ps4-bpcie.c` / `bpcie_msi_unmask` duplicated | Half-applied v60 slices on Docker volume | `git reset --hard && clean -fdx` in volume (see `atv-kernel-crashniels-tree.sh`); `docker volume rm -f atv-kernel-src` if still bad |
| `rm: cannot remove '/var/tmp/atv-crashniels-linux': Device or resource busy` | `ATV_KERNEL_RECLONE=1` + mounted volume | Do **not** `rm -rf` the mount; reset git in-place or remove volume while no container runs |
| `corrupt patch` on `ps4-bpcie.c` slice | Truncated monolithic v60 split | Fixed hunk counts in `slices/0002-southbridge-v60/`; add `glue_write32` inline |
| `ps4-bpcie-icc.c` patch does not apply | meerzulee ICC vs crashniels flow | Full ICC slice **optional**; use `0002k-bpcie-icc-diag-crashniels.patch` |
| `corrupt patch` / silent skip on `0002m` | Hand-edited unified diff | Regenerate with Docker: apply `0002f`+`0002i`, temp commit, edit, `git diff HEAD` (see script in chat / regen notes) |
| `bpcie_create_irq_domain` conflicting types | Wrong prototype in `baikal.h` | `struct irq_domain *bpcie_create_irq_domain(struct bpcie_dev *, struct pci_dev *)` |
| `icc_i2c_*` still missing prototype | Declarations only in `baikal.h` | Declare in **`aeolia.h`** (`icc/i2c.c` includes aeolia) |
| Manual power button after kexec prep fails | Orbis app gone after handoff | **`boot-payload.c`:** `sceKernelReboot` when **`out.rc!=0`** (no reboot on stage-11 success) |
| `Runtime snapshot belongs to a different archive` | `runtime/manifest.json` stale vs assets | `scripts/lib/atv-runtime-preflight.sh` before docker release |
| `Invalid snapshot path` / missing `usr/sbin/androidtv-ps4-start` | Probe (stripped) `initramfs.cpio.xz` used as full-repack parent | `bash scripts/android-tv-restore-full-initramfs.sh`; probe PKG via `ATV_INITRAMFS_PROBE=1` (skips full repack) |
| Optional patch vanished (b137 diag) | `optional` used to hide `--check` failures | Required patches use `git apply --check` first (`atv-kernel-patch-flow.sh`) |
| v60 slice partially applied | Non-strict slice dir used to continue | Any slice `failed > 0` aborts (`atv-kernel-patch-flow.sh`) |
| `text_files` stale | Only initramfs SHA checked | `atv_runtime_manifest_text_files_preflight` |
| Kernel FTP’d without payload | `boot-inputs.h` CRC drift | `ensure_payload_crcs` in `android-tv-build-live.sh` |
| K1-0 neocine: `rsync … signing_key.pem: Permission denied (13)` → exit 23, old bzImage kept | linux-pro tree key is mode 600 for another user | Exclude `certs/signing_key.{pem,x509}` from rsync; kbuild regenerates the key |
| K1-0 neocine: `No rule to make target net/netfilter/xt_TCPMSS.o` | Case-insensitive APFS source tree keeps only one of each case pair (13 groups: xt_TCPMSS/xt_tcpmss, xt_MARK.h/xt_mark.h, ipt_ECN.h …) | Build script restores all colliding paths from the tree’s git into the case-sensitive volume |
| K1-0 neocine: kconfig option silently missing (e.g. `IP_NF_NAT`) | `scripts/config --enable` without its deps (`NF_CONNTRACK`, `NF_NAT`) → olddefconfig drops it | Enable deps explicitly; verify list in the build script fails on any `MISS` |
| K1-0 neocine `PIN=1 FAST=1`: pin gate fails (MII/USB-net removed, MEDIA/CEC/PS4_CEC added) | `FAST=1` skips `cp base.config .config` and reuses the stale b277 `.config` left in the build volume — the same drift that gave b277 no HDMI | Pinned builds always start from the base config (`PIN=1` forces the copy); the gate caught it before compile |
| Android 13 `system_server` dies every ~5 s at `INetd.bandwidthSetGlobalAlert` (b280, boot animation forever) | K1 5.4 kernel had no `xt_quota2` (out-of-tree AOSP match; the 6.15 `.ko` is rejected on 5.4) → netd global alert fails → fatal in system_server → zygote restart loop | b281: `kernel/baikal/xt_quota2/` (AOSP 5.15 source + namespace patch + 5.4 compat) built in with `QUOTA2_LOG` |
| `kexec: cache hit` after flipping a loader switch in `build-id.h` (e.g. `ATV_MINIMAL_STOCK_BAIKAL`) → PKG ships the **old** loader | kexec cache keyed on loader **source** only; build-id switches mirrored into CFLAGS were not in the key (b280 caught it). b270 "stock parity" and other switch-only builds may never have had their loader change | `build-kexec.py`: switches are part of the cache key (`kexec-flags.json`); a changed switch forces a rebuild |

**Patch fail-safe flow**

```bash
bash scripts/android-tv-kernel-patches-validate.sh   # lint + full apply, no compile
ATV_KERNEL_FAST=0 bash scripts/android-tv-kernel-docker-run.sh
```

Re-run after image rebuild:

```bash
cd /Users/Shared/dev/ps4-android-tv-pro
bash scripts/android-tv-link-linux-pro-shared.sh
bash scripts/macos-docker-ubuntu-build-image.sh
ATV_KEXEC_FORCE=1 bash scripts/android-tv-build-live.sh release   # once, refresh kexec headers
```