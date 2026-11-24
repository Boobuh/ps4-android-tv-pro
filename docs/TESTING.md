# Testing

## Unit tests (100% on `atv_lib`)

Pure Python helpers used by `build-kexec.py`, `build-payload.py`, repack, and kernel stamp logic:

```bash
bash scripts/run-unit-tests.sh          # fast (~1s); wall-clock cap ATV_UNIT_TEST_TIMEOUT=45 (default)
ATV_COVERAGE=1 bash scripts/run-unit-tests.sh   # 100% gate on atv_lib via .coveragerc

Strips `*/tools/bin` from PATH so the ps4-linux-pro `git` wrapper cannot recurse during `kernel_patch_fingerprint` tests.
```

Coverage writes to **`$TMPDIR/atv-lib-$UID.coverage`** (not under `/Users/Shared/build`).

## What is *not* 100% unit-testable here

| Area | Why | How we validate |
|------|-----|-----------------|
| Linux kernel compile | millions of lines, hardware | `scripts/android-tv-build-live.sh kernel` |
| Docker PKG / OpenOrbis | amd64 .NET + 3 GiB artifact | `android-tv-docker-release.sh` + `pkg_validate` |
| PS4 console / HDMI | device-only | FTP logs, manual boot |

Upstream **release-1.0** tests under `releases/release-1.0/tests/` compile FreeBSD/Linux C harnesses — run in Linux Docker only:

```bash
ATV_RUN_LEGACY_TESTS=1 bash scripts/run-unit-tests.sh --ignore=tests/unit \
  releases/release-1.0/tests/test_copy.py
```