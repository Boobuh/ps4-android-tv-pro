#!/usr/bin/env bash
# Build android-tv-ps4 Baikal bzImage (6.15.4). Requires Linux x86_64 + kernel build deps.
# Kernel tree: crashniels/linux (ps4-linux-6.15.y-baikal) when sony-jaguar-devs/ps4-linux is unreachable.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REL="${ROOT}/releases/release-1.0"
KERNEL_PATCH_APPLY_ID="crashniels-slices-v11"
IN_DOCKER=false
[[ -f /.dockerenv ]] || [[ "${KERNEL_SRC_IN_CONTAINER:-}" == 1 ]] && IN_DOCKER=true
# shellcheck source=lib/atv-kernel-crashniels-tree.sh
source "$ROOT/scripts/lib/atv-kernel-crashniels-tree.sh"
# shellcheck source=lib/atv-kernel-patch-flow.sh
source "$ROOT/scripts/lib/atv-kernel-patch-flow.sh"
atv_kernel_tree_paths "$ROOT"

# macOS /Users/Shared bind-mounts are case-insensitive: git + kernel tree corrupt (ipt_ECN vs ipt_ecn).
if $IN_DOCKER && [[ "${ATV_KERNEL_DOCKER_TREE:-1}" == 1 ]]; then
  DEPS="/var/tmp/atv-crashniels-linux"
  BUILD_ROOT="/var/tmp/atv-kernel-build-out"
  OUT="${BUILD_ROOT}/arch/x86/boot/bzImage"
  export CCACHE_DIR="${CCACHE_DIR:-/var/tmp/atv-kernel-ccache}"
  echo "ATV kernel: source+O=tree in /var/tmp (case-sensitive; not host build/android-tv-kernel/deps)"
fi

if [[ ! -d "$REL" ]]; then
  echo "Missing $REL — check ps4-android-tv-pro checkout"
  exit 1
fi

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "Run on Linux (macOS: scripts/android-tv-kernel-docker-run.sh)"
  exit 2
fi

atv_kernel_tree_ensure "$DEPS"

PATCH_SKIP=false
if [[ "${ATV_KERNEL_FAST:-1}" == 1 ]] && atv_kernel_stamp_matches; then
  if grep -q 'ps4_acpi_sci_irq_alloc' "$DEPS/arch/x86/platform/ps4/ps4.c" 2>/dev/null \
    && grep -q 'bpcie_status() == 1' "$DEPS/drivers/ps4/ps4-apcie-icc.c" 2>/dev/null \
    && grep -q 'bpcie_config_msi' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null \
    && grep -q 'usleep_range(500, 1000)' "$DEPS/drivers/ps4/ps4-bpcie-icc.c" 2>/dev/null \
    && atv_kernel_early_boot_diag_present; then
    PATCH_SKIP=true
    echo "ATV kernel: fast path — stamp + Baikal v60 markers in tree"
  else
    echo "ATV kernel: stamp match but tree needs patches (new Docker volume or markers missing)"
  fi
fi

echo "ATV_STAGE: kernel/patches"
echo "Kernel patch policy: $KERNEL_PATCH_APPLY_ID (monolithic 0002/0001 never on crashniels baikal)"
atv_kernel_lint_patch_files "$REL"

atv_kernel_apply_patch "$REL/kernel/liverpool-primary-formats.patch" optional
atv_kernel_apply_patch "$REL/kernel/baikal-sdhci.patch" optional
atv_kernel_apply_patch "$REL/kernel/sky2-no-baikal.patch" optional
crashniels_baikal_branch() {
  [[ -f "$DEPS/drivers/ps4/baikal.h" ]] || return 1
  [[ -f "$DEPS/drivers/ps4/ps4-bpcie-icc.c" ]] || return 1
  grep -q 'BAIKAL_NUM_FUNCS' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null
}
if ! $PATCH_SKIP; then
  if crashniels_baikal_branch; then
    echo "0001-baikal-southbridge-support.patch: skip (crashniels ps4-linux-6.15.y-baikal already has southbridge)"
  else
    atv_kernel_apply_patch "$REL/kernel/baikal/0001-baikal-southbridge-support.patch" optional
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
  atv_kernel_apply_patch "$REL/kernel/baikal/0002f-crashniels-kernel-warnings.patch"
  atv_kernel_apply_patch "$REL/kernel/baikal/0002i-crashniels-irq-apcie-warnings.patch"
  atv_kernel_apply_patch "$REL/kernel/baikal/0002m-crashniels-driver-prototypes-warnings.patch"
}

apply_crashniels_warning_fixes_fast() {
  # Patch stamp hit: still apply warning slices if missing (e.g. after adding 0002h).
  local h
  for h in "$REL/kernel/baikal/0002f-crashniels-kernel-warnings.patch" \
    "$REL/kernel/baikal/0002i-crashniels-irq-apcie-warnings.patch" \
    "$REL/kernel/baikal/0002m-crashniels-driver-prototypes-warnings.patch"; do
    atv_patch_already_in_tree "$h" || atv_kernel_apply_patch "$h"
  done
}

apply_baikal_southbridge_v60_msi() {
  local dir="$REL/kernel/baikal/slices/0002-southbridge-v60"
  if [[ ! -d "$dir" ]]; then
    PYTHONPATH="$ROOT/releases/release-1.0" python3 "$ROOT/scripts/lib/split-git-patch.py" \
      "$REL/kernel/baikal/0002-linux-ps4-v60-baikal-display.patch" "$dir"
  fi
  # meerzulee v60 southbridge MSI + ICC (not in crashniels); ps4-linux neocine path relies on 5.4 — 6.15 needs this.
  for p in \
    drivers__ps4__baikal.h.patch \
    drivers__ps4__aeolia-baikal.h.patch \
    drivers__ps4__ps4-bpcie.c.patch; do
    atv_kernel_apply_patch "$dir/$p"
  done
  atv_kernel_apply_patch "$dir/drivers__ps4__ps4-bpcie-icc.c.patch" optional
  atv_kernel_apply_patch "$REL/kernel/baikal/0002k-bpcie-icc-diag-crashniels.patch" optional
  atv_kernel_apply_patch "$REL/kernel/baikal/0002l-bpcie-icc-poll-crashniels.patch"
  atv_kernel_inject_early_boot_diag
  atv_kernel_apply_patch "$dir/drivers__iommu__amd__iommu.c.patch" optional
}

apply_v60_slices() {
  local slices_b slices_c
  # Never apply 0002-linux-ps4-v60-baikal-display.patch wholesale (duplicates ps4-bpcie + wrong context on crashniels).
  apply_crashniels_warning_fixes
  atv_kernel_apply_patch "$REL/kernel/baikal/0002a-ps4-acpi-sci.patch"
  atv_kernel_apply_patch "$REL/kernel/baikal/0002j-icc-reboot-fallback.patch"
  apply_baikal_southbridge_v60_msi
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
  atv_kernel_apply_slice_dir "$slices_b" "v60 display (amdgpu)"
  atv_kernel_apply_slice_dir "$slices_c" "v60 xhci-aeolia"
  apply_ps4_bridge_v60_crashniels
  atv_kernel_apply_patch "$REL/kernel/baikal/0002p-ps4-initrd-high-mem.patch" optional
  atv_kernel_ps4_initrd_fixup_present || atv_kernel_inject_ps4_initrd_fixup
  atv_kernel_head64_boot_marker_present || atv_kernel_inject_head64_boot_marker
  atv_kernel_inject_ps4_post_initrd_hooks
  atv_kernel_apply_patch "$REL/kernel/baikal/0002q-baikal-probe-nomodeset-early-printk.patch" optional
}

apply_ps4_bridge_v60_crashniels() {
  local bridge_ps4="$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c"
  local patch="$REL/kernel/baikal/0002e-crashniels-ps4-bridge-v60.patch"
  if grep -q 'ps4_bridge_mode_fixup' "$bridge_ps4" 2>/dev/null; then
    echo "0002e: ps4_bridge v60 already in tree"
    if grep -q 'ps4_bridge_disable' "$bridge_ps4" 2>/dev/null; then
      atv_kernel_apply_patch "$REL/kernel/baikal/0002g-ps4-bridge-v60-deadcode.patch"
    fi
    atv_kernel_inject_ps4_bridge_prototypes
    return 0
  fi
  if [[ -f "$patch" ]]; then
    atv_kernel_apply_patch "$patch"
    atv_kernel_apply_patch "$REL/kernel/baikal/0002g-ps4-bridge-v60-deadcode.patch"
    atv_kernel_inject_ps4_bridge_prototypes
    return 0
  fi
  ensure_ps4_bridge_probe_stub
  atv_kernel_inject_ps4_bridge_prototypes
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
  baikal_icc_reboot_fixed || atv_kernel_apply_patch "$REL/kernel/baikal/0002j-icc-reboot-fallback.patch"
  baikal_southbridge_msi_present || apply_baikal_southbridge_v60_msi
  baikal_icc_poll_present || atv_kernel_apply_patch "$REL/kernel/baikal/0002l-bpcie-icc-poll-crashniels.patch"
  atv_kernel_apply_patch "$REL/kernel/baikal/0002p-ps4-initrd-high-mem.patch" optional
  atv_kernel_ps4_initrd_fixup_present || atv_kernel_inject_ps4_initrd_fixup
  atv_kernel_head64_boot_marker_present || atv_kernel_inject_head64_boot_marker
  atv_kernel_apply_patch "$REL/kernel/baikal/0002q-baikal-probe-nomodeset-early-printk.patch" optional
  atv_kernel_early_boot_diag_present || atv_kernel_inject_early_boot_diag
  atv_kernel_inject_ps4_post_initrd_hooks
  baikal_v60_present || {
    echo "ERROR: stamp match but Baikal v60 markers missing — ATV_KERNEL_FAST=0 once"
    exit 1
  }
  baikal_southbridge_msi_present || {
    echo "ERROR: stamp match but southbridge MSI v60 missing — ATV_KERNEL_FAST=0 once"
    exit 1
  }
  baikal_icc_poll_present || {
    echo "ERROR: stamp match but ICC poll (0002l) missing — ATV_KERNEL_FAST=0 once"
    exit 1
  }
  echo "Baikal v60: present (fast path)"
elif baikal_v60_present && baikal_southbridge_msi_present && baikal_icc_poll_present; then
  echo "Baikal v60: ACPI SCI + southbridge MSI + ICC poll + display slices present"
elif baikal_v60_present; then
  echo "Baikal v60: display present; applying southbridge MSI + ICC poll (v8)"
  apply_baikal_southbridge_v60_msi
  baikal_southbridge_msi_present || {
    echo "ERROR: southbridge MSI v60 missing after slices (ps4-bpcie.c bpcie_config_msi)"
    exit 1
  }
  baikal_icc_poll_present || atv_kernel_apply_patch "$REL/kernel/baikal/0002l-bpcie-icc-poll-crashniels.patch"
else
  apply_v60_slices
  baikal_v60_present || {
    echo "ERROR: Baikal v60 ACPI SCI still missing after 0002a (see arch/x86/platform/ps4/ps4.c)"
    exit 1
  }
  baikal_southbridge_msi_present || {
    echo "ERROR: southbridge MSI v60 missing after apply_v60_slices"
    exit 1
  }
  baikal_icc_poll_present || {
    echo "ERROR: ICC poll (0002l) missing after apply_v60_slices"
    exit 1
  }
fi

# 0002r: Baikal EMC/WDT TSC calibration off by default (neocine 5.4 parity).
# Runs on the fast path too (atv_kernel_apply_patch is a no-op when PATCH_SKIP=true).
apply_baikal_calibrate_parity() {
  local p="$REL/kernel/baikal/0002r-ps4-baikal-calibrate-54-parity.patch"
  local f="$DEPS/arch/x86/platform/ps4/calibrate.c"
  if grep -q 'ATV 0002r' "$f" 2>/dev/null; then
    echo "0002r: Baikal calibrate parity already in tree"
    return 0
  fi
  git -C "$DEPS" apply --whitespace=nowarn "$p" || {
    echo "ERROR: 0002r does not apply to $f"
    exit 1
  }
  echo "0002r: applied Baikal calibrate parity (skip EMC/WDT MMIO; ps4_emc_calibrate=1 re-enables)"
}
apply_baikal_calibrate_parity

if [[ -f "$DEPS/drivers/ps4/ps4-bpcie.c" ]]; then
  dup=$(grep -c '^static void bpcie_msi_unmask' "$DEPS/drivers/ps4/ps4-bpcie.c" || true)
  if [[ "${dup:-0}" -gt 1 ]]; then
    echo "ERROR: ps4-bpcie.c looks duplicated (${dup}× bpcie_msi_unmask) — reset tree and re-run (no patch --forward)"
    exit 1
  fi
fi

atv_kernel_inject_ps4_post_initrd_hooks
atv_kernel_assert_baikal_policy

# Baikal Ethernet module sources from android-tv-ps4
if ! $PATCH_SKIP; then
  cp "$REL/kernel/baikal/psx_mts_net.c" "$REL/kernel/baikal/mts_net_core.h" "$DEPS/drivers/net/ethernet/" 2>/dev/null || \
    cp "$REL/kernel/baikal/psx_mts_net.c" "$REL/kernel/baikal/mts_net_core.h" "$DEPS/drivers/net/ethernet/marvell/" 2>/dev/null || true
fi
atv_kernel_write_patch_stamp

if [[ -n "${ATV_KERNEL_PATCHES_ONLY:-}" ]]; then
  echo "ATV_KERNEL_PATCHES_ONLY=1 — stopping before olddefconfig/make"
  exit 0
fi

# Fail fast: wrong O= → ln source Permission denied → outputmakefile Error 1.
atv_kernel_assert_build_root_ok "$DEPS" "$BUILD_ROOT" || exit 1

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
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="${line%%=*}"
  if grep -q "^${key}=" "$BUILD_ROOT/.config" 2>/dev/null; then
    sed -i.bak "s|^${key}=.*|${line}|" "$BUILD_ROOT/.config"
    continue
  fi
  echo "$line" >>"$BUILD_ROOT/.config"
done <"$REL/kernel/baikal-kernel-logging.fragment"
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="${line%%=*}"
  if grep -q "^${key}=" "$BUILD_ROOT/.config" 2>/dev/null; then
    sed -i.bak "s|^${key}=.*|${line}|" "$BUILD_ROOT/.config"
    continue
  fi
  echo "$line" >>"$BUILD_ROOT/.config"
done <"$REL/kernel/baikal-amdgpu-module.fragment"
# b247: force PSI off before olddefconfig (neocine parity / K6).
if [[ -f "$REL/kernel/baikal-psi-off.fragment" ]]; then
  if grep -q '^CONFIG_PSI=y' "$BUILD_ROOT/.config" 2>/dev/null; then
    sed -i.bak 's|^CONFIG_PSI=y|# CONFIG_PSI is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_PSI is not set' "$BUILD_ROOT/.config" 2>/dev/null; then
    echo '# CONFIG_PSI is not set' >>"$BUILD_ROOT/.config"
  fi
  sed -i.bak '/^# CONFIG_PSI_DEFAULT_DISABLED is not set$/d;/^CONFIG_PSI_DEFAULT_DISABLED=y$/d' "$BUILD_ROOT/.config" || true
fi
# b252: HZ_PERIODIC before olddefconfig (K11 sole axis; supersedes K7 NO_HZ_IDLE pin).
if [[ -f "$REL/kernel/baikal-hz-periodic.fragment" ]]; then
  sed -i.bak 's|^CONFIG_NO_HZ_IDLE=y|# CONFIG_NO_HZ_IDLE is not set|;s|^# CONFIG_HZ_PERIODIC is not set|CONFIG_HZ_PERIODIC=y|;s|^CONFIG_NO_HZ_FULL=y|# CONFIG_NO_HZ_FULL is not set|' "$BUILD_ROOT/.config"
  grep -q '^CONFIG_HZ_PERIODIC=y' "$BUILD_ROOT/.config" || echo 'CONFIG_HZ_PERIODIC=y' >>"$BUILD_ROOT/.config"
  if grep -q '^CONFIG_NO_HZ_IDLE=y' "$BUILD_ROOT/.config"; then
    sed -i.bak 's|^CONFIG_NO_HZ_IDLE=y|# CONFIG_NO_HZ_IDLE is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_NO_HZ_IDLE is not set' "$BUILD_ROOT/.config"; then
    echo '# CONFIG_NO_HZ_IDLE is not set' >>"$BUILD_ROOT/.config"
  fi
  sed -i.bak '/^CONFIG_NO_HZ_FULL=y$/d' "$BUILD_ROOT/.config" || true
  grep -q '^# CONFIG_NO_HZ_FULL is not set' "$BUILD_ROOT/.config" || echo '# CONFIG_NO_HZ_FULL is not set' >>"$BUILD_ROOT/.config"
fi
# b249: TICK_CPU_ACCOUNTING before olddefconfig (neocine parity / K8 sole axis).
if [[ -f "$REL/kernel/baikal-tick-accounting.fragment" ]]; then
  sed -i.bak 's|^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y|# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set|;s|^# CONFIG_TICK_CPU_ACCOUNTING is not set|CONFIG_TICK_CPU_ACCOUNTING=y|' "$BUILD_ROOT/.config"
  sed -i.bak '/^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y$/d' "$BUILD_ROOT/.config" || true
  grep -q '^# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set' "$BUILD_ROOT/.config" || echo '# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set' >>"$BUILD_ROOT/.config"
  grep -q '^CONFIG_TICK_CPU_ACCOUNTING=y' "$BUILD_ROOT/.config" || echo 'CONFIG_TICK_CPU_ACCOUNTING=y' >>"$BUILD_ROOT/.config"
fi
rm -f "$BUILD_ROOT/.config.bak"
make -C "$DEPS" O="$BUILD_ROOT" olddefconfig
# olddefconfig can revert CONFIG_CMDLINE / DRM_AMDGPU / PSI / HZ / tick accounting — always re-apply.
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="${line%%=*}"
  case "$key" in
  CONFIG_CMDLINE_BOOL|CONFIG_CMDLINE|CONFIG_CMDLINE_FROM_BOOTLOADER)
    if grep -q "^${key}=" "$BUILD_ROOT/.config" 2>/dev/null; then
      sed -i.bak "s|^${key}=.*|${line}|" "$BUILD_ROOT/.config"
    else
      echo "$line" >>"$BUILD_ROOT/.config"
    fi
    ;;
  esac
done <"$REL/kernel/baikal-cmdline.fragment"
# b243: olddefconfig was flipping DRM_AMDGPU back to =y (builtin Gladius probe
# hangs before rdinit=/init on Baikal Pro). Re-assert module after olddefconfig.
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="${line%%=*}"
  if grep -q "^${key}=" "$BUILD_ROOT/.config" 2>/dev/null; then
    sed -i.bak "s|^${key}=.*|${line}|" "$BUILD_ROOT/.config"
  else
    echo "$line" >>"$BUILD_ROOT/.config"
  fi
done <"$REL/kernel/baikal-amdgpu-module.fragment"
# b247: re-assert PSI off after olddefconfig (same class as DRM_AMDGPU=m pin).
if [[ -f "$REL/kernel/baikal-psi-off.fragment" ]]; then
  if grep -q '^CONFIG_PSI=y' "$BUILD_ROOT/.config" 2>/dev/null; then
    sed -i.bak 's|^CONFIG_PSI=y|# CONFIG_PSI is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_PSI is not set' "$BUILD_ROOT/.config" 2>/dev/null; then
    echo '# CONFIG_PSI is not set' >>"$BUILD_ROOT/.config"
  fi
  sed -i.bak '/^# CONFIG_PSI_DEFAULT_DISABLED is not set$/d;/^CONFIG_PSI_DEFAULT_DISABLED=y$/d' "$BUILD_ROOT/.config" || true
fi
# b252: re-assert HZ_PERIODIC after olddefconfig (K11).
if [[ -f "$REL/kernel/baikal-hz-periodic.fragment" ]]; then
  sed -i.bak 's|^# CONFIG_HZ_PERIODIC is not set|CONFIG_HZ_PERIODIC=y|;s|^CONFIG_NO_HZ_IDLE=y|# CONFIG_NO_HZ_IDLE is not set|;s|^CONFIG_NO_HZ_FULL=y|# CONFIG_NO_HZ_FULL is not set|' "$BUILD_ROOT/.config"
  grep -q '^CONFIG_HZ_PERIODIC=y' "$BUILD_ROOT/.config" || echo 'CONFIG_HZ_PERIODIC=y' >>"$BUILD_ROOT/.config"
  if grep -q '^CONFIG_NO_HZ_IDLE=y' "$BUILD_ROOT/.config"; then
    sed -i.bak 's|^CONFIG_NO_HZ_IDLE=y|# CONFIG_NO_HZ_IDLE is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_NO_HZ_IDLE is not set' "$BUILD_ROOT/.config"; then
    echo '# CONFIG_NO_HZ_IDLE is not set' >>"$BUILD_ROOT/.config"
  fi
  if grep -q '^CONFIG_NO_HZ_FULL=y' "$BUILD_ROOT/.config"; then
    sed -i.bak 's|^CONFIG_NO_HZ_FULL=y|# CONFIG_NO_HZ_FULL is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_NO_HZ_FULL is not set' "$BUILD_ROOT/.config"; then
    echo '# CONFIG_NO_HZ_FULL is not set' >>"$BUILD_ROOT/.config"
  fi
fi
# b249: re-assert TICK_CPU_ACCOUNTING after olddefconfig.
if [[ -f "$REL/kernel/baikal-tick-accounting.fragment" ]]; then
  if grep -q '^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y' "$BUILD_ROOT/.config"; then
    sed -i.bak 's|^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y|# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set|' "$BUILD_ROOT/.config"
  elif ! grep -q '^# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set' "$BUILD_ROOT/.config"; then
    echo '# CONFIG_VIRT_CPU_ACCOUNTING_GEN is not set' >>"$BUILD_ROOT/.config"
  fi
  sed -i.bak 's|^# CONFIG_TICK_CPU_ACCOUNTING is not set|CONFIG_TICK_CPU_ACCOUNTING=y|' "$BUILD_ROOT/.config"
  grep -q '^CONFIG_TICK_CPU_ACCOUNTING=y' "$BUILD_ROOT/.config" || echo 'CONFIG_TICK_CPU_ACCOUNTING=y' >>"$BUILD_ROOT/.config"
  # Drop GEN select residue so choice stays tick-based.
  sed -i.bak '/^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y$/d' "$BUILD_ROOT/.config" || true
fi
rm -f "$BUILD_ROOT/.config.bak"
if ! grep -qE '^CONFIG_CMDLINE="(acpi=off )?pci=nocrs' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_CMDLINE missing after olddefconfig"
  grep '^CONFIG_CMDLINE=' "$BUILD_ROOT/.config" || true
  exit 1
fi
if grep -q '^CONFIG_PSI=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_PSI must be disabled for b247 K6 (neocine parity)"
  grep 'PSI' "$BUILD_ROOT/.config" || true
  exit 1
fi
if ! grep -q '^# CONFIG_PSI is not set' "$BUILD_ROOT/.config"; then
  echo "ERROR: missing '# CONFIG_PSI is not set' after olddefconfig"
  exit 1
fi
if ! grep -q '^CONFIG_HZ_PERIODIC=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_HZ_PERIODIC=y required for b252 K11"
  grep -E 'HZ_PERIODIC|NO_HZ' "$BUILD_ROOT/.config" || true
  exit 1
fi
if grep -q '^CONFIG_NO_HZ_IDLE=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: CONFIG_NO_HZ_IDLE must be disabled for b252 K11 (HZ_PERIODIC)"
  grep -E 'HZ_PERIODIC|NO_HZ' "$BUILD_ROOT/.config" || true
  exit 1
fi
if grep -q '^CONFIG_NO_HZ_FULL=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: CONFIG_NO_HZ_FULL must be disabled for b252 K11"
  grep -E 'HZ_PERIODIC|NO_HZ' "$BUILD_ROOT/.config" || true
  exit 1
fi
if ! grep -q '^CONFIG_TICK_CPU_ACCOUNTING=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_TICK_CPU_ACCOUNTING=y required for b249 K8 (neocine parity)"
  grep -E 'TICK_CPU_ACCOUNTING|VIRT_CPU_ACCOUNTING' "$BUILD_ROOT/.config" || true
  exit 1
fi
if grep -q '^CONFIG_VIRT_CPU_ACCOUNTING_GEN=y' "$BUILD_ROOT/.config"; then
  echo "ERROR: CONFIG_VIRT_CPU_ACCOUNTING_GEN must be disabled for b249 K8"
  grep -E 'TICK_CPU_ACCOUNTING|VIRT_CPU_ACCOUNTING' "$BUILD_ROOT/.config" || true
  exit 1
fi
# panic=0 (b169+) preferred for soft-reboot/scratch; panic=30 also acceptable (b156).
if ! grep -qE 'panic=(0|30)' "$REL/kernel/baikal-cmdline.fragment" || \
   ! grep -qE 'panic=(0|30)' "$BUILD_ROOT/.config" 2>/dev/null; then
  echo "ERROR: CONFIG_CMDLINE must include panic=0 or panic=30 — baikal-cmdline.fragment not applied"
  grep '^CONFIG_CMDLINE=' "$BUILD_ROOT/.config"
  exit 1
fi
# b188 postmortem: builtin CMDLINE must not enable UART earlycon (appended on x86).
if grep -Eq 'earlycon=|earlyprintk|C890E000' <<<"$(grep '^CONFIG_CMDLINE=' "$REL/kernel/baikal-cmdline.fragment" "$BUILD_ROOT/.config" 2>/dev/null)"; then
  echo "ERROR: CONFIG_CMDLINE must not contain earlycon/earlyprintk/C890E000 (b188 white-LED hang)"
  grep '^CONFIG_CMDLINE=' "$BUILD_ROOT/.config" || true
  exit 1
fi
if grep -q . < <(grep -E 'earlycon=|earlyprintk|C890E000' "$REL/kernel/baikal/bootargs.baikal.txt" 2>/dev/null | grep -v '^[[:space:]]*#'); then
  echo "ERROR: bootargs.baikal.txt must not contain earlycon/earlyprintk/C890E000"
  exit 1
fi
if ! grep -q '^CONFIG_DRM_AMDGPU=m' "$BUILD_ROOT/.config"; then
  echo "ERROR: Baikal CONFIG_DRM_AMDGPU must be module (=m), not built-in"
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
# b243: ship amdgpu.ko for DRM_AMDGPU=m (initramfs loads it after /init).
echo "ATV_STAGE: kernel/modules (amdgpu.ko)"
make -C "$DEPS" O="$BUILD_ROOT" -j"$MAKE_JOBS" modules
MOD_STAGE="${ARTIFACT_ROOT}/modules-stage"
rm -rf "$MOD_STAGE"
make -C "$DEPS" O="$BUILD_ROOT" modules_install INSTALL_MOD_PATH="$MOD_STAGE" INSTALL_MOD_STRIP=1
AMDGPU_KO="$(find "$MOD_STAGE" -name amdgpu.ko -print -quit 2>/dev/null | head -1 || true)"
[[ -n "$AMDGPU_KO" && -f "$AMDGPU_KO" ]] || {
  echo "ERROR: amdgpu.ko missing after modules_install (DRM_AMDGPU must be =m)" >&2
  exit 1
}
MODVER="$(printf '%s\n' "$AMDGPU_KO" | sed -n 's|.*/lib/modules/\([^/]*\)/.*|\1|p')"
[[ -n "$MODVER" ]] || MODVER="6.15.4-androidtv-ps4-aeolia"
# Normalize to the runtime module tree Android already uses.
EXTRA_REL="lib/modules/6.15.4-androidtv-ps4-aeolia/extra/amdgpu.ko"
EXTRA_DIR="${REL}/runtime/lib/modules/6.15.4-androidtv-ps4-aeolia/extra"
ADDITIONS_DIR="${ROOT}/build/android-tv-runtime-additions"
mkdir -p "$EXTRA_DIR" "$ADDITIONS_DIR/$(dirname "$EXTRA_REL")"
cp -f "$AMDGPU_KO" "$EXTRA_DIR/amdgpu.ko"
cp -f "$AMDGPU_KO" "$ADDITIONS_DIR/$EXTRA_REL"
# Also keep uname -r path with optional '+' for init fallbacks.
mkdir -p "${REL}/runtime/lib/modules/${MODVER}/extra"
cp -f "$AMDGPU_KO" "${REL}/runtime/lib/modules/${MODVER}/extra/amdgpu.ko"
python3 - "$EXTRA_REL" "$EXTRA_DIR/amdgpu.ko" <<'PY'
import hashlib, sys
from pathlib import Path
relpath, ko = sys.argv[1], Path(sys.argv[2])
sha = hashlib.sha256(ko.read_bytes()).hexdigest()
# Keep out of runtime-additions.json / initramfs (16 MiB xz budget).
print(f"amdgpu.ko staged (not in initramfs): {relpath} sha256={sha[:16]}… size={ko.stat().st_size}")
PY
echo "Staged amdgpu.ko → runtime extra only (not initramfs; modver=$MODVER size=$(wc -c <"$EXTRA_DIR/amdgpu.ko"))"

if ! grep -q 'ps4_android_map_high_initrd' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null; then
	echo "ERROR: setup.c missing PS4 high-initrd inject"
	exit 1
fi

mkdir -p "$ARTIFACT_ROOT"
BZ_OUT="${ARTIFACT_ROOT}/bzImage-baikal"
cp "$OUT" "$BZ_OUT"
python3 "${ROOT}/scripts/lib/atv-bzimage-initrd-max.py" "$BZ_OUT"
ASSETS_BZ="${ROOT}/build/android-tv-assets/bzImage-baikal"
mkdir -p "$(dirname "$ASSETS_BZ")"
cp -f "$BZ_OUT" "$ASSETS_BZ"
BYTES=$(wc -c < "$BZ_OUT")
echo "Built: $BZ_OUT ($BYTES bytes)"
echo "Copied: $ASSETS_BZ"
sha256sum "$BZ_OUT"
python3 -c "import zlib; d=open('$BZ_OUT','rb').read(); print(f'CRC32 0x{zlib.crc32(d):08x}')"