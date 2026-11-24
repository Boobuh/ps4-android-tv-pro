#!/usr/bin/env bash
# Build android-tv-ps4 Baikal bzImage (6.15.4). Requires Linux x86_64 + kernel build deps.
# Kernel tree: crashniels/linux (ps4-linux-6.15.y-baikal) when sony-jaguar-devs/ps4-linux is unreachable.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REL="${ROOT}/releases/release-1.0"
KERNEL_PATCH_APPLY_ID="crashniels-slices-v6"
IN_DOCKER=false
[[ -f /.dockerenv ]] || [[ "${KERNEL_SRC_IN_CONTAINER:-}" == 1 ]] && IN_DOCKER=true
# shellcheck source=lib/atv-kernel-crashniels-tree.sh
source "$ROOT/scripts/lib/atv-kernel-crashniels-tree.sh"
atv_kernel_tree_paths "$ROOT"

if [[ ! -d "$REL" ]]; then
  echo "Missing $REL — check ps4-android-tv-pro checkout"
  exit 1
fi

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "Run on Linux (macOS: scripts/android-tv-kernel-docker-run.sh)"
  exit 2
fi

atv_kernel_tree_ensure "$DEPS"
if $IN_DOCKER; then
  echo "ATV kernel: Docker uses host-backed $DEPS (no /var/tmp reclone)"
fi

PATCH_SKIP=false
if [[ "${ATV_KERNEL_FAST:-1}" == 1 ]] && atv_kernel_stamp_matches; then
  PATCH_SKIP=true
  echo "ATV kernel: skipping patch apply (stamp match)"
fi

echo "ATV_STAGE: kernel/patches"
echo "Kernel patch policy: $KERNEL_PATCH_APPLY_ID (monolithic 0002/0001 never on crashniels baikal)"

patch_already_in_tree() {
  local p="$1"
  git -C "$DEPS" apply --reverse --check --whitespace=nowarn "$p" 2>/dev/null
}

apply_patch() {
  $PATCH_SKIP && return 0
  local p="$1"
  local optional="${2:-}"
  [[ -f "$p" ]] || return 0
  local name
  name="$(basename "$p")"
  if patch_already_in_tree "$p"; then
    echo "$name: already in kernel tree"
    return 0
  fi
  if [[ "$optional" == optional ]]; then
    if git -C "$DEPS" apply --whitespace=nowarn "$p" 2>/dev/null; then
      [[ -n "${ATV_KERNEL_PATCH_VERBOSE:-}" ]] && echo "$name: applied"
      return 0
    fi
    [[ -n "${ATV_KERNEL_PATCH_VERBOSE:-}" ]] && echo "$name: skip (crashniels base)"
    return 0
  fi
  echo "Applying $name"
  if git -C "$DEPS" apply --whitespace=nowarn "$p"; then
    return 0
  fi
  echo "PATCH FAILED: $p"
  exit 1
}

apply_patch_slice_dir() {
  $PATCH_SKIP && return 0
  local dir="$1"
  local label="$2"
  local p applied=0 skipped=0
  shopt -s nullglob
  if [[ ! -d "$dir" ]]; then
    echo "WARNING: missing patch slice dir $dir"
    return 0
  fi
  for p in "$dir"/*.patch; do
    if [[ "$label" == "v60 display (amdgpu)" ]] && [[ "$(basename "$p")" == drivers__gpu__drm__amd__amdgpu__ps4_bridge.c.patch ]] \
      && [[ -f "$REL/kernel/baikal/0002e-crashniels-ps4-bridge-v60.patch" ]]; then
      echo "  ~ skip $(basename "$p") (use 0002e-crashniels-ps4-bridge-v60.patch)"
      continue
    fi
    if patch_already_in_tree "$p"; then
      skipped=$((skipped + 1))
      continue
    fi
    if git -C "$DEPS" apply --whitespace=nowarn "$p" 2>/dev/null; then
      applied=$((applied + 1))
      [[ -n "${ATV_KERNEL_PATCH_VERBOSE:-}" ]] && echo "  + $(basename "$p")"
    else
      skipped=$((skipped + 1))
      [[ -n "${ATV_KERNEL_PATCH_VERBOSE:-}" ]] && echo "  - $(basename "$p")"
    fi
  done
  shopt -u nullglob
  echo "$label: ${applied} applied, ${skipped} already present or N/A on this base"
}

apply_patch "$REL/kernel/liverpool-primary-formats.patch" optional
apply_patch "$REL/kernel/baikal-sdhci.patch" optional
apply_patch "$REL/kernel/sky2-no-baikal.patch" optional
crashniels_baikal_branch() {
  [[ -f "$DEPS/drivers/ps4/baikal.h" ]] || return 1
  [[ -f "$DEPS/drivers/ps4/ps4-bpcie-icc.c" ]] || return 1
  grep -q 'BAIKAL_NUM_FUNCS' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null
}
if ! $PATCH_SKIP; then
  if crashniels_baikal_branch; then
    echo "0001-baikal-southbridge-support.patch: skip (crashniels ps4-linux-6.15.y-baikal already has southbridge)"
  else
    apply_patch "$REL/kernel/baikal/0001-baikal-southbridge-support.patch" optional
  fi
fi

acpi_osl_ps4_irq() {
  grep -q 'request_irq(irq, acpi_irq, IRQF_SHARED, "acpi"' "$DEPS/drivers/acpi/osl.c" 2>/dev/null
}

baikal_v60_present() {
  grep -q 'ps4_acpi_sci_irq_alloc' "$DEPS/arch/x86/platform/ps4/ps4.c" 2>/dev/null && acpi_osl_ps4_irq
}

baikal_icc_reboot_fixed() {
  grep -q 'bpcie_status() == 1' "$DEPS/drivers/ps4/ps4-apcie-icc.c" 2>/dev/null
}

apply_crashniels_warning_fixes() {
  apply_patch "$REL/kernel/baikal/0002f-crashniels-kernel-warnings.patch"
  apply_patch "$REL/kernel/baikal/0002h-crashniels-southbridge-warnings.patch"
}

apply_crashniels_warning_fixes_fast() {
  # Patch stamp hit: still apply warning slices if missing (e.g. after adding 0002h).
  local h
  for h in "$REL/kernel/baikal/0002f-crashniels-kernel-warnings.patch" \
    "$REL/kernel/baikal/0002h-crashniels-southbridge-warnings.patch"; do
    patch_already_in_tree "$h" || apply_patch "$h"
  done
}

apply_v60_slices() {
  local slices_b slices_c
  # Never apply 0002-linux-ps4-v60-baikal-display.patch wholesale (duplicates ps4-bpcie + wrong context on crashniels).
  apply_crashniels_warning_fixes
  apply_patch "$REL/kernel/baikal/0002a-ps4-acpi-sci.patch"
  apply_patch "$REL/kernel/baikal/0002j-icc-reboot-fallback.patch"
  slices_b="$REL/kernel/baikal/slices/0002b"
  slices_c="$REL/kernel/baikal/slices/0002c"
  if [[ ! -d "$slices_b" ]] || [[ -z "$(ls -A "$slices_b" 2>/dev/null)" ]]; then
    python3 "$ROOT/scripts/lib/split-git-patch.py" \
      "$REL/kernel/baikal/0002b-amdgpu-display-v60.patch" "$slices_b"
  fi
  if [[ ! -d "$slices_c" ]] || [[ -z "$(ls -A "$slices_c" 2>/dev/null)" ]]; then
    python3 "$ROOT/scripts/lib/split-git-patch.py" \
      "$REL/kernel/baikal/0002c-xhci-baikal.patch" "$slices_c"
  fi
  apply_patch_slice_dir "$slices_b" "v60 display (amdgpu)"
  apply_patch_slice_dir "$slices_c" "v60 xhci-aeolia"
  apply_ps4_bridge_v60_crashniels
}

apply_ps4_bridge_v60_crashniels() {
  local bridge_ps4="$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c"
  local patch="$REL/kernel/baikal/0002e-crashniels-ps4-bridge-v60.patch"
  if grep -q 'ps4_bridge_mode_fixup' "$bridge_ps4" 2>/dev/null; then
    echo "0002e: ps4_bridge v60 already in tree"
    if grep -q 'ps4_bridge_disable' "$bridge_ps4" 2>/dev/null; then
      apply_patch "$REL/kernel/baikal/0002g-ps4-bridge-v60-deadcode.patch"
    fi
    return 0
  fi
  if [[ -f "$patch" ]]; then
    echo "Applying 0002e-crashniels-ps4-bridge-v60.patch"
    if git -C "$DEPS" apply --whitespace=nowarn "$patch"; then
      apply_patch "$REL/kernel/baikal/0002g-ps4-bridge-v60-deadcode.patch"
      return 0
    fi
    echo "ERROR: 0002e ps4_bridge v60 patch failed (HDMI requires this on Baikal Pro)"
    exit 1
  fi
  ensure_ps4_bridge_probe_stub
}

ensure_ps4_bridge_probe_stub() {
  local bridge_ps4="$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c"
  local patch="$REL/kernel/baikal/0002d-crashniels-ps4-bridge-probe-stub.patch"
  if ! grep -q 'ps4_bridge_probe_lane_status' "$DEPS/drivers/gpu/drm/amd/amdgpu/atombios_crtc.c" 2>/dev/null; then
    return 0
  fi
  if grep -q '^void ps4_bridge_probe_lane_status' "$bridge_ps4" 2>/dev/null; then
    return 0
  fi
  if [[ -f "$patch" ]] && git -C "$DEPS" apply --whitespace=nowarn "$patch" 2>/dev/null; then
    echo "0002d: applied ps4_bridge_probe_lane_status stub"
    return 0
  fi
  printf '\n/* crashniels: stub when v60 ps4_bridge slice N/A */\nvoid ps4_bridge_probe_lane_status(const char *tag)\n{\n\t(void)tag;\n}\n' >>"$bridge_ps4"
  echo "0002d: appended ps4_bridge_probe_lane_status stub to ps4_bridge.c"
}

if $PATCH_SKIP; then
  apply_crashniels_warning_fixes_fast
  baikal_icc_reboot_fixed || apply_patch "$REL/kernel/baikal/0002j-icc-reboot-fallback.patch"
  baikal_v60_present || {
    echo "ERROR: stamp match but Baikal v60 markers missing — ATV_KERNEL_FAST=0 once"
    exit 1
  }
  echo "Baikal v60: present (fast path)"
elif baikal_v60_present; then
  echo "Baikal v60: ACPI SCI + display slices present"
else
  apply_v60_slices
  baikal_v60_present || {
    echo "ERROR: Baikal v60 ACPI SCI still missing after 0002a (see arch/x86/platform/ps4/ps4.c)"
    exit 1
  }
fi

if [[ -f "$DEPS/drivers/ps4/ps4-bpcie.c" ]]; then
  dup=$(grep -c '^static void bpcie_msi_unmask' "$DEPS/drivers/ps4/ps4-bpcie.c" || true)
  if [[ "${dup:-0}" -gt 1 ]]; then
    echo "ERROR: ps4-bpcie.c looks duplicated (${dup}× bpcie_msi_unmask) — reset tree and re-run (no patch --forward)"
    exit 1
  fi
fi

# Baikal Ethernet module sources from android-tv-ps4
if ! $PATCH_SKIP; then
  cp "$REL/kernel/baikal/psx_mts_net.c" "$REL/kernel/baikal/mts_net_core.h" "$DEPS/drivers/net/ethernet/" 2>/dev/null || \
    cp "$REL/kernel/baikal/psx_mts_net.c" "$REL/kernel/baikal/mts_net_core.h" "$DEPS/drivers/net/ethernet/marvell/" 2>/dev/null || true
  atv_kernel_write_patch_stamp
fi

if [[ -n "${ATV_KERNEL_PATCHES_ONLY:-}" ]]; then
  echo "ATV_KERNEL_PATCHES_ONLY=1 — stopping before olddefconfig/make"
  exit 0
fi

mkdir -p "$BUILD_ROOT"
cp "$REL/kernel/config" "$BUILD_ROOT/.config"
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="${line%%=*}"
  if grep -q "^${key}=" "$BUILD_ROOT/.config" 2>/dev/null; then
    if [[ "$key" == CONFIG_CMDLINE ]]; then
      sed -i.bak "s|^CONFIG_CMDLINE=.*|${line}|" "$BUILD_ROOT/.config"
    fi
    continue
  fi
  echo "$line" >>"$BUILD_ROOT/.config"
done <"$REL/kernel/baikal-cmdline.fragment"
rm -f "$BUILD_ROOT/.config.bak"
make -C "$DEPS" O="$BUILD_ROOT" olddefconfig
if ! grep -q '^CONFIG_CMDLINE="pci=nocrs' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_CMDLINE missing after olddefconfig"
  exit 1
fi
echo "ATV_STAGE: kernel/compile"
MAKE_JOBS="${ATV_MAKE_JOBS:-$(nproc)}"
if command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="${CCACHE_DIR:-$ARTIFACT_ROOT/ccache}"
  mkdir -p "$CCACHE_DIR"
  export CC="ccache gcc"
  ccache -M "${ATV_CCACHE_SIZE:-8G}" >/dev/null 2>&1 || true
  echo "ATV kernel: ccache $CCACHE_DIR (hits speed incremental compiles)"
fi
make -C "$DEPS" O="$BUILD_ROOT" -j"$MAKE_JOBS" bzImage

mkdir -p "$ARTIFACT_ROOT"
BZ_OUT="${ARTIFACT_ROOT}/bzImage-baikal"
cp "$OUT" "$BZ_OUT"
BYTES=$(wc -c < "$BZ_OUT")
echo "Built: $BZ_OUT ($BYTES bytes)"
sha256sum "$BZ_OUT"
python3 -c "import zlib; d=open('$BZ_OUT','rb').read(); print(f'CRC32 0x{zlib.crc32(d):08x}')"