#!/usr/bin/env bash
# prepare-build + build-release for custom bzImage-baikal (Linux amd64 Docker).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/docker-ubuntu-build-image.sh
source "$ROOT/scripts/lib/docker-ubuntu-build-image.sh"
# shellcheck source=lib/atv-docker-volumes.sh
source "$ROOT/scripts/lib/atv-docker-volumes.sh"
atv_docker_extra_build_mounts "$ROOT"
docker_ubuntu_build_image_ensure "$ROOT"
LOG="${1:-$ROOT/tmp/android-tv-release-build.log}"
SDK="${ROOT}/vendor/OpenOrbis/PS4Toolchain"
ASSETS="${ROOT}/build/android-tv-assets"

[[ -x "$SDK/bin/linux/PkgTool.Core" ]] || { echo "Missing OpenOrbis at $SDK"; exit 1; }
[[ -f "$ASSETS/linux.elf" ]] || { echo "Missing $ASSETS/linux.elf"; exit 1; }
[[ -f "$ASSETS/bzImage-baikal" ]] || { echo "Missing $ASSETS/bzImage-baikal"; exit 1; }
# shellcheck source=lib/atv-runtime-preflight.sh
source "$ROOT/scripts/lib/atv-runtime-preflight.sh"
# shellcheck source=lib/atv-payload-preflight.sh
source "$ROOT/scripts/lib/atv-payload-preflight.sh"
# shellcheck source=lib/atv-boot-profile.sh
source "$ROOT/scripts/lib/atv-boot-profile.sh"
if [[ "${ATV_R2_FULL_KEEP_RELEASE:-}" == 1 ]]; then
  # K1-c/d: full R2 keep (neocine + Nazky Arch rescue + R2 bootargs/vram).
  export ATV_ALLOW_R2_REFERENCE=1
  export ATV_BOOT_PROFILE="${ATV_BOOT_PROFILE:-r2}"
  export ATV_SKIP_INITRAMFS_REPACK=1
  export ATV_SKIP_INITRAMFS_PIN=1
  export ATV_INITRAMFS_PROBE=0
  bash "$ROOT/scripts/android-tv-r2-sync-assets.sh"
  # Optional sole-axis bootarg append on R2 keep (mutually exclusive levers).
  args="$ROOT/build/android-tv-assets/bootargs.txt"
  append_bootarg() {
    local flag="$1" tag="$2"
    if ! grep -q -F "$flag" "$args"; then
      tr -d '\n' <"$args" >"$args.tmp"
      printf ' %s\n' "$flag" >>"$args.tmp"
      mv "$args.tmp" "$args"
      if [[ -d "$ROOT/build/android-tv-package/assets" ]]; then
        cp -f "$args" "$ROOT/build/android-tv-package/assets/bootargs.txt"
      fi
      echo "$tag: appended $flag → bootargs $(wc -c <"$args")B"
    fi
  }
  # K1-d: pci=biosirq — No (b256): regressed to pre-/init.
  if [[ "${ATV_R2_BIOSIRQ:-}" == 1 ]]; then
    append_bootarg 'pci=biosirq' 'K1-d'
  fi
  # K1-e: amdgpu.msi=0 — No (b257): cik_ih sw_init -22.
  if [[ "${ATV_R2_AMDGPU_MSI0:-}" == 1 ]]; then
    append_bootarg 'amdgpu.msi=0' 'K1-e'
  fi
  # K1-g: amdgpu.dpm=0 on pure G2 (after K1-f SDMA MMIO hang). Classic PS4 Linux.
  if [[ "${ATV_R2_AMDGPU_DPM0:-}" == 1 ]]; then
    append_bootarg 'amdgpu.dpm=0' 'K1-g'
  fi
  # K1-j: amdgpu.aspm=0 — No (b263): /init Yes; same sdma0 -110.
  if [[ "${ATV_R2_AMDGPU_ASPM0:-}" == 1 ]]; then
    append_bootarg 'amdgpu.aspm=0' 'K1-j'
  fi
  # K1-k: cg/pg mask — No (b264): pre-/init regression vs b263.
  if [[ "${ATV_R2_AMDGPU_CGPG0:-}" == 1 ]]; then
    append_bootarg 'amdgpu.cg_mask=0' 'K1-k'
    append_bootarg 'amdgpu.pg_mask=0' 'K1-k'
  fi
  # K1-l: amdgpu.runpm=0 on pure G2 (after cg/pg banned).
  if [[ "${ATV_R2_AMDGPU_RUNPM0:-}" == 1 ]]; then
    append_bootarg 'amdgpu.runpm=0' 'K1-l'
  fi
  # K1-m: skip cik_sdma (ip block 5) so dirty sdma0 -110 cannot abort whole probe.
  # DCE/GFX stay; goal = fb0/HDMI without SDMA ring test. Softreset still banned.
  if [[ "${ATV_R2_AMDGPU_NOSDMA:-}" == 1 ]]; then
    append_bootarg 'amdgpu.ip_block_mask=0xffffffdf' 'K1-m'
  fi
  # K1-o: exact ps4-linux-pro Baikal bootargs (+ optional neocine-mts bzImage).
  # Never-break: no drm.edid_firmware; acpi=noirq + clocksource=tsc + amdgpu.dpm=0.
  if [[ "${ATV_R2_LINUX_PRO_PARITY:-}" == 1 ]]; then
    lp_boot="${ATV_LINUX_PRO_BOOTARGS:-/Users/Shared/dev/ps4-linux-pro/downloads/ps4-linux-baikal/bootargs.txt}"
    lp_mts="${ATV_LINUX_PRO_MTS_BZIMAGE:-/Users/Shared/dev/ps4-linux-pro/downloads/ps4-linux-baikal/bzImage-neocine-1.1-mts}"
    [[ -f "$lp_boot" ]] || { echo "ERROR: missing linux-pro bootargs: $lp_boot" >&2; exit 1; }
    python3 - "$lp_boot" "$args" <<'PY'
from pathlib import Path
import sys
src, dst = Path(sys.argv[1]), Path(sys.argv[2])
text = src.read_text().replace("\r\n", "\n").replace("\r", "\n").strip() + "\n"
# Refuse edid_firmware — blanks HDMI on proven Baikal Pro stack.
assert "drm.edid_firmware" not in text, text
assert "acpi=noirq" in text and "amdgpu.dpm=0" in text and "clocksource=tsc" in text
dst.write_text(text)
print(f"K1-o: linux-pro bootargs → {dst.stat().st_size}B")
print(text.strip())
PY
    if [[ -d "$ROOT/build/android-tv-package/assets" ]]; then
      cp -f "$args" "$ROOT/build/android-tv-package/assets/bootargs.txt"
    fi
    if [[ "${ATV_R2_LINUX_PRO_MTS:-}" == 1 ]]; then
      [[ -f "$lp_mts" ]] || { echo "ERROR: missing neocine-mts: $lp_mts" >&2; exit 1; }
      cp -f "$lp_mts" "$ROOT/build/android-tv-assets/bzImage-baikal"
      if [[ -d "$ROOT/build/android-tv-package/assets" ]]; then
        cp -f "$lp_mts" "$ROOT/build/android-tv-package/assets/bzImage-baikal"
      fi
      echo "K1-o: neocine-mts → bzImage-baikal ($(wc -c <"$ROOT/build/android-tv-assets/bzImage-baikal")B)"
    fi
  fi
  atv_boot_profile_assert_clean "$ROOT"
  echo "baikal earlycon preflight: skipped (R2 full keep)"
  echo "initramfs pin check: skipped (R2 Nazky rescue != Android runtime-inputs)"
elif [[ "${ATV_K1A_NEOCINE_PROBE:-}" == 1 ]]; then
  # K1-a/b: neocine bzImage + probe initrd (not a silent Arch R2 ship).
  # MODE=a android-pro args/vram4096; MODE=b R2 bootargs/vram1024 (sole axis vs a).
  export ATV_ALLOW_R2_REFERENCE=1
  export ATV_K1_MODE="${ATV_K1_MODE:-a}"
  export ATV_BOOT_PROFILE="${ATV_BOOT_PROFILE:-k1${ATV_K1_MODE}}"
  export ATV_INITRAMFS_PROBE=1
  bash "$ROOT/scripts/android-tv-k1a-prepare-assets.sh"
  atv_boot_profile_assert_clean "$ROOT"
  if [[ "${ATV_K1_MODE:-a}" == "b" ]]; then
    echo "baikal earlycon preflight: skipped (K1-b R2 cmdline)"
  else
    atv_baikal_no_earlycon_preflight "$ROOT"
  fi
else
  atv_boot_profile_sync_assets "$ROOT"
  # O2 Android return: carry b265 HDMI fix onto clean android-pro cmdline.
  if [[ "${ATV_ANDROID_AMDGPU_RUNPM0:-}" == 1 ]]; then
    args="$ROOT/build/android-tv-assets/bootargs.txt"
    # Strip comments/non-ASCII (stray junk must never reach the kernel cmdline).
    python3 - "$args" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
lines = []
for line in p.read_text(encoding='utf-8', errors='replace').splitlines():
    s = line.strip()
    if not s or s.startswith('#'):
        continue
    lines.append(''.join(ch for ch in s if 32 <= ord(ch) < 127))
text = ' '.join(lines).strip()
if 'amdgpu.runpm=0' not in text:
    text = (text + ' amdgpu.runpm=0').strip()
p.write_text(text + '\n', encoding='ascii')
print(f'O2: android-pro bootargs {p.stat().st_size}B (runpm0)')
PY
    if [[ -d "$ROOT/build/android-tv-package/assets" ]]; then
      cp -f "$args" "$ROOT/build/android-tv-package/assets/bootargs.txt"
    fi
  fi
  atv_boot_profile_assert_clean "$ROOT"
  atv_baikal_no_earlycon_preflight "$ROOT"
fi
atv_runtime_preflight "$ROOT"

mkdir -p "$(dirname "$LOG")"
ATV_RELEASE_INCREMENTAL="${ATV_RELEASE_INCREMENTAL:-1}"
exec docker run --rm --platform linux/amd64 --user root \
  -v "$ROOT:/work" "${ATV_DOCKER_EXTRA_MOUNTS[@]}" -w /work \
  -e OO_PS4_TOOLCHAIN=/work/vendor/OpenOrbis/PS4Toolchain \
  -e DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
  -e ATV_KEXEC_RELAX_CONFIRMED=1 \
  -e ATV_DOCKER_PREBAKED=1 \
  -e "ATV_RELEASE_INCREMENTAL=${ATV_RELEASE_INCREMENTAL}" \
  -e "ATV_SKIP_INITRAMFS_REPACK=${ATV_SKIP_INITRAMFS_REPACK:-}" \
  -e "ATV_SKIP_INITRAMFS_PIN=${ATV_SKIP_INITRAMFS_PIN:-}" \
  -e "ATV_INITRAMFS_PROBE=${ATV_INITRAMFS_PROBE:-}" \
  -e "ATV_BUNDLE_STOCK_LOADER=${ATV_BUNDLE_STOCK_LOADER:-}" \
  -e "ATV_BOOT_PROFILE=${ATV_BOOT_PROFILE:-android-pro}" \
  "$ATV_DOCKER_UBUNTU_IMAGE" bash -lc "
set -e
source /work/scripts/lib/docker-incontainer-bootstrap.sh
if ! docker_build_deps_ready; then
  docker_apt_install git python3 python3-pip python3-pil cpio xz-utils \
    clang-18 lld-18 gcc make binutils ca-certificates libssl3 openssl libicu74 \
    timidity freepats unzip curl wine64 wine32:i386
  update-alternatives --install /usr/bin/clang clang /usr/bin/clang-18 100
  update-alternatives --install /usr/bin/ld.lld ld.lld /usr/bin/ld.lld-18 100
fi
ln -sf clang-18 /usr/local/bin/clang-18 2>/dev/null || true
ln -sf ld.lld-18 /usr/local/bin/ld.lld-18 2>/dev/null || true
source /work/scripts/lib/atv-repack-prereqs.sh
atv_repack_ensure_cc_symlink
bash /work/scripts/android-tv-install-libssl11-docker.sh
if ! ldconfig -p 2>/dev/null | grep -q 'libssl.so.1.1'; then
  echo \"ERROR: libssl.so.1.1 required for PkgTool.Core (Ubuntu 24.04)\" >&2
  echo \"  Rebuild image: bash scripts/macos-docker-ubuntu-build-image.sh\" >&2
  exit 1
fi

if [[ ! -d /work/build/android-tv-prepared/payload ]]; then
  bash scripts/android-tv-prepare-build.sh
else
  echo \"Using existing /work/build/android-tv-prepared\"
fi

# Probe replaces the full cpio; never run full repack against a probe asset.
if [[ \"\${ATV_INITRAMFS_PROBE:-}\" == 1 ]]; then
  echo \"ATV_INITRAMFS_PROBE=1 — skip full repack; build probe initramfs from backup\"
  bash /work/scripts/android-tv-build-probe-initramfs.sh
elif [[ \"\${ATV_SKIP_INITRAMFS_REPACK:-}\" != 1 ]]; then
  bash /work/scripts/android-tv-repack-initramfs.sh
else
  echo \"ATV_SKIP_INITRAMFS_REPACK=1 — using existing initramfs in assets\"
fi

if [[ \"\${ATV_RELEASE_INCREMENTAL:-}\" == 1 ]] && [[ -d /work/build/android-tv-package ]]; then
  echo \"ATV release: incremental (keeping android-tv-package)\"
  rm -rf /work/build/android-tv-dist
else
  rm -rf /work/build/android-tv-package /work/build/android-tv-dist
fi
python3 /work/releases/release-1.0/build-release.py \
  --sdk /work/vendor/OpenOrbis/PS4Toolchain \
  --template /work/build/android-tv-prepared/template \
  --objects /work/build/android-tv-prepared/objects \
  --runtime /work/build/android-tv-prepared/template \
  --assets /work/build/android-tv-assets \
  --probe-build /work/build/android-tv-prepared/payload \
  --probe-linker /work/releases/release-1.0/helpers/linker.x \
  --build /work/build/android-tv-package \
  --output /work/build/android-tv-dist
" 2>&1 | tee "$LOG"