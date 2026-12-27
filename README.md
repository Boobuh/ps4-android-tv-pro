# ps4-android-tv-pro (Boobuh)

**Status:** public. **Android TV boots and runs on a Baikal PS4 Pro (CUH-7216B)** — see [docs/FORK-CHANGES.md](docs/FORK-CHANGES.md) and the [experiment log](docs/BAIKAL-BOOT-EXPERIMENT-LOG.md). **License:** [MIT](LICENSE) (forks and pull requests welcome). See [CONTRIBUTING.md](CONTRIBUTING.md).

Baikal **PS4 Pro** Android TV fork: upstream [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4) plus crashniels **6.15** kernel (v60 display / `ps4_bridge`), HDD logging, EDID, and PKG build tooling.

**Linux on PS4** lives in a separate repo: [Boobuh/ps4-linux-pro](https://github.com/Boobuh/ps4-linux-pro).  
What that repo proved for Baikal Pro (cmdline, HDMI, USB, LAN, kexec quiesce) and how to reuse it here: [`docs/LINUX-PRO-TRANSFER.md`](docs/LINUX-PRO-TRANSFER.md).

## Quick start

```bash
# OpenOrbis SDK (required for PKG)
git clone https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain vendor/OpenOrbis

# Build assets (fetch or copy bzImage / initramfs into build/android-tv-assets/)
bash scripts/android-tv-build-live.sh all

# Upload
PS4_HOST=10.0.1.23 bash scripts/android-tv-upload-pkg.sh
```

See `docs/PS4-ANDROID-TV-BAIKAL-PRO-FIX.md` for Baikal Pro / Gladius bring-up.

### macOS (Homebrew / `rg` / agents)

One-time on this machine:

```bash
bash scripts/macos-install-homebrew.sh   # ~/.homebrew if no sudo, or /opt/homebrew when available
bash scripts/macos-ps4-dev-deps.sh       # ssh, docker CLI, rg, brew on PATH
```

New terminals (and Cursor’s zsh) load `~/.zshenv` — repo PATH + `brew shellenv`. Repo scripts source `scripts/lib/repo-path.sh` (includes `tools/bin/brew` and `tools/bin/rg` shims). Optional admin install to `/opt/homebrew` avoids slow source builds at `~/.homebrew`.

## Layout

| Path | Purpose |
|------|---------|
| `releases/release-1.0/` | Runtime, kernel patches, build-release.py |
| `scripts/` | Docker kernel + PKG pipeline |
| `build/android-tv-assets/` | bzImage-baikal, initramfs, PKG inputs |
| `tools/ps4-android-tv-console.swift` | FTP log pull from Mac |

## Upstream

Fork base commit carried from `odiecay/android-tv-ps4` (`main`). Android TV application code and release layout remain upstream; Baikal-specific deltas are under `releases/release-1.0/kernel/baikal/` and repo `scripts/`.