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
| `bpcie_init_usb` / `icc_reboot` / `sc_devfn` unused | WIP crashniels southbridge | Patch `0002h` (`drivers/ps4` ccflags) |
| `ps4_bridge` missing prototypes | v60 helpers without header | Patch `0002h` (`CFLAGS_ps4_bridge.o`) |
| `irqdomain.h: pci_msi_domain_write_msg` / `bpcie_init_usb` u32 MMIO / `ps4-apcie` `%08x` BAR | crashniels WIP types | Patch `0002i` |
| `.config: override: CMDLINE_BOOL` / `DRM_AMDGPU` / `PSTORE` | Base `kernel/config` disagrees with fragments | Align `releases/release-1.0/kernel/config` (`=m`, `CMDLINE_BOOL=y`, `PSTORE=y`) |
| Installer ETA/speed wrong (huge MiB/s, ~0 min) | Lifetime average + verify memcmp counted as copy | `image-copy.c`: progress only on writes; `installer-ui.c`: EMA, 256 KiB samples, reset per phase |
| `.config: override: reassigning to symbol CMDLINE_BOOL` | Fragment duplicated kconfig keys | Merge in `android-tv-kernel-baikal-build.sh` (no duplicate BOOL) |
| `ld: linux_thunk.o: missing .note.GNU-stack` | Assembly note missing | `linux_thunk.S` + `-Wa,--noexecstack` / `-Wl,--no-warn-rwx-segments` for kexec |
| `ld: RWX permissions` on kexec/boot-payload | Intentional PIE loaders | Harmless; linker warned suppressed where supported |
| `ipt_ECN.c` / `xt_CONNMARK` / dirty git after `reset --hard` on Mac | **Case-insensitive** `/Users/Shared` kernel git tree | Docker: **`ATV_KERNEL_DOCKER_TREE=1`** (default) — clone+build under `/var/tmp` in container |
| `corrupt ps4-bpcie.c` / `bpcie_msi_unmask` duplicated | Half-applied v60 slices on Docker volume | `git reset --hard && clean -fdx` in volume (see `atv-kernel-crashniels-tree.sh`); `docker volume rm -f atv-kernel-src` if still bad |
| `rm: cannot remove '/var/tmp/atv-crashniels-linux': Device or resource busy` | `ATV_KERNEL_RECLONE=1` + mounted volume | Do **not** `rm -rf` the mount; reset git in-place or remove volume while no container runs |
| `corrupt patch` on `ps4-bpcie.c` slice | Truncated monolithic v60 split | Fixed hunk counts in `slices/0002-southbridge-v60/`; add `glue_write32` inline |
| `ps4-bpcie-icc.c` patch does not apply | meerzulee ICC vs crashniels flow | Full ICC slice **optional**; use `0002k-bpcie-icc-diag-crashniels.patch` |
| `corrupt patch` / silent skip on `0002m` | Hand patch vs moved line numbers | Use **`atv_kernel_inject_early_boot_diag`** (see `0002m-early-boot-diag.md`) |
| `Runtime snapshot belongs to a different archive` | `runtime/manifest.json` stale vs assets | `scripts/lib/atv-runtime-preflight.sh` before docker release |
| Optional patch vanished (b137 diag) | `optional` used to hide `--check` failures | Required patches use `git apply --check` first (`atv-kernel-patch-flow.sh`) |
| v60 slice partially applied | Non-strict slice dir used to continue | Any slice `failed > 0` aborts (`atv-kernel-patch-flow.sh`) |
| `text_files` stale | Only initramfs SHA checked | `atv_runtime_manifest_text_files_preflight` |
| Kernel FTP’d without payload | `boot-inputs.h` CRC drift | `ensure_payload_crcs` in `android-tv-build-live.sh` |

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