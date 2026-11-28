# Contributing

This repository is **private** while Baikal Pro boot work is in progress. When it goes public, the same workflow applies for everyone.

## How to contribute (collaborators)

1. **Fork** `Boobuh/ps4-android-tv-pro` (requires GitHub access to the repo — ask for a collaborator invite while private).
2. Create a **branch** from `main` with a focused change (kernel inject, loader, docs, console scripts).
3. Open a **pull request** against `main` with:
   - Build ID / kernel CRC if you changed `releases/release-1.0/source/build-id.h`
   - Console FTP evidence when the change targets boot (`docs/BAIKAL-BOOT-EXPERIMENT-LOG.md` row)
4. Use **conventional commits** (`feat:`, `fix:`, `docs:`, `chore:`).

## Do not commit

- `.env`, credentials, or console IPs you do not want shared (use `PS4_HOST` locally).
- Built `*.pkg` or large binaries (`build/` is gitignored).

## Experiment log

Kernel or PKG boot experiments must update `docs/BAIKAL-BOOT-EXPERIMENT-LOG.md` so we do not re-test ruled-out paths.

## Upstream

Application and release layout derive from [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4). Keep upstream licenses in vendored trees.