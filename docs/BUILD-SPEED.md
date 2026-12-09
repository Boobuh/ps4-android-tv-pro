# Faster Android TV builds (~10× on iteration loops)

Full **kernel + release** from a cold Mac (Docker amd64) is still **one long run**. These changes make **repeat** work much faster.

## One-time setup

```bash
cd /Users/Shared/dev/ps4-android-tv-pro
bash scripts/macos-docker-ubuntu-build-image.sh   # builds android-tv-build:24.04-v4 (no per-run apt)
```

Give Docker **more CPUs/RAM** in Docker Desktop (Settings → Resources). On an M5, try:

```bash
export ATV_MAKE_JOBS=12   # or physical core count
```

## What was slow (and what we fixed)

| Bottleneck | Fix |
|------------|-----|
| `git reset --hard && git clean -fdx` every kernel build → full recompile | **`ATV_KERNEL_FAST=1`** (default): patch stamp; keep patched tree + out-of-tree `build-out/` |
| `apt-get install` every Docker `--rm` run | **Prebaked image** `24.04-v4` + skip apt when tools present |
| 20× `make clean` for kexec firmware blobs | **`build-kexec.py` cache** (`kexec-build.json` + per-fw `.source_stamp`) |
| Wipe `android-tv-package` every release | **`ATV_RELEASE_INCREMENTAL=1`** (default): keep package dir, refresh assets |
| macOS re-clone kernel tree every Docker run | **Named volumes** `atv-kernel-{src,out,ccache}` + **`ATV_KERNEL_DOCKER_TREE=1`** |
| Kernel-only iteration | **`bash scripts/android-tv-fast-kernel-pkg.sh`** after `build-live.sh kernel` |

## Commands (fast paths)

```bash
# Edit kernel patches → incremental compile (typical: minutes, not ~30–60 min)
bash scripts/android-tv-build-live.sh kernel

# Only initramfs / CMDLINE / runtime scripts changed (no kexec, no kernel)
bash scripts/android-tv-repack-initramfs-docker.sh
ATV_RELEASE_INCREMENTAL=1 bash scripts/android-tv-build-live.sh release

# New bzImage only → refresh boot payload CRCs (no full build-release)
bash scripts/android-tv-payload-only-rebuild.sh
bash scripts/android-tv-docker-pkg-only.sh

# Full pipeline when you must
ATV_KERNEL_FAST=0 ATV_KEXEC_FORCE=1 ATV_RELEASE_INCREMENTAL=0 \
  bash scripts/android-tv-build-live.sh all
```

## Environment reference

| Variable | Default | Meaning |
|----------|---------|---------|
| `ATV_KERNEL_FAST` | `1` | Skip tree reset/repatch when `.patch-stamp` matches |
| `ATV_KERNEL_RECLONE` | off | Nuke `deps/crashniels-linux` and re-clone |
| `ATV_MAKE_JOBS` | `nproc` | `make -j` for kernel |
| `CCACHE_DIR` | `build/android-tv-kernel/ccache` | Kernel object cache |
| `ATV_RELEASE_INCREMENTAL` | `1` | Keep `build/android-tv-package` between releases |
| `ATV_KEXEC_FORCE` | off | Rebuild all kexec firmware blobs |
| `ATV_KEXEC_FORCE_FW` | off | Rebuild kexec even when per-fw stamp matches |

## Realistic speedup

- **Patch-only kernel tweak:** often **5–15×** (incremental `make` + no reset).
- **Initramfs / docs / EDID only:** **~10×** vs full `all` (repack + incremental release + kexec cache).
- **First build / Dockerfile / branch bump:** still one slow run.

Force cold behavior when debugging strange linker or kexec issues:  
`ATV_KERNEL_FAST=0 ATV_KEXEC_FORCE=1 ATV_RELEASE_INCREMENTAL=0`.

## Measured kernel wall times (do not guess)

Machine-readable log: [`KERNEL-BUILD-TIMING.json`](KERNEL-BUILD-TIMING.json).  
Hint for agents / AwaitShell:

```bash
bash scripts/android-tv-kernel-build-wait-hint.sh --fast0   # cold rebuild
bash scripts/android-tv-kernel-build-wait-hint.sh --fast1   # incremental
```

| Sample | Mode | Wall clock | Notes |
|--------|------|------------|-------|
| **b247** `1.1-b247-psi-off` (2026-12-08) | `ATV_KERNEL_FAST=0` | **18m 2.104s** (`1082104` ms) | Warm Docker; CRC `0xe5163aee` |
| **b248** `1.1-b248-nohz-idle` (2026-12-08) | `ATV_KERNEL_FAST=0` | **94m 1s** (`5641000` ms) | After Docker Desktop restart (colder caches); CRC `0xb2da207f` |
| **b249** `1.1-b249-tick-accounting` (2026-12-09) | `ATV_KERNEL_FAST=0` | **85m 26s** (`5126000` ms) | Warm-ish Docker; CRC `0x297f19a6` |
| **b252** `1.1-b252-hz-periodic` (2026-12-09) | `ATV_KERNEL_FAST=0` | **3m 34s** (`214000` ms) | Warm object reuse; CRC `0x47ff08c0` |

**Predict / wait:** `bash scripts/android-tv-kernel-build-wait-hint.sh --fast0` → uses **max** FAST=0 sample × 1.15 (currently ~**108 min** / `6475000` ms). Prefer poll_pattern `Kernel wall time:` (avoids matching hint text).  
`android-tv-build-live.sh kernel` records each run into the JSON automatically.