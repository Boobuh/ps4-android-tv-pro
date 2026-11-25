# Sourced by android-tv-kernel-baikal-build.sh — fail-safe git apply + Baikal markers.
# Requires: DEPS, REL, ROOT; caller may set PATCH_SKIP=true on kernel fast path.

atv_patch_already_in_tree() {
	local p="$1"
	git -C "$DEPS" apply --reverse --check --whitespace=nowarn "$p" 2>/dev/null
}

# required (default) | optional — optional never aborts; required runs --check before apply.
atv_kernel_apply_patch() {
	$PATCH_SKIP && return 0
	local p="$1"
	local mode="${2:-required}"
	[[ -f "$p" ]] || return 0
	local name
	name="$(basename "$p")"
	if atv_patch_already_in_tree "$p"; then
		echo "$name: already in kernel tree"
		return 0
	fi
	if ! git -C "$DEPS" apply --check --whitespace=nowarn "$p" >/dev/null 2>&1; then
		if [[ "$mode" == optional ]]; then
			echo "OPTIONAL: $name — does not apply to this tree (skipped)"
			return 0
		fi
		echo "PATCH CHECK FAILED: $name"
		git -C "$DEPS" apply --check --whitespace=nowarn "$p" 2>&1 | tail -5
		echo "  Fix the patch file or run: ATV_KERNEL_FAST=0 bash scripts/android-tv-kernel-docker-run.sh"
		exit 1
	fi
	echo "Applying $name"
	git -C "$DEPS" apply --whitespace=nowarn "$p" || {
		echo "PATCH FAILED: $p"
		exit 1
	}
}

# strict=1: any slice that fails --check (and is not already applied) aborts the build.
atv_kernel_apply_slice_dir() {
	$PATCH_SKIP && return 0
	local dir="$1" label="$2" strict="${3:-0}"
	local p applied=0 skipped=0 failed=0 na=0
	shopt -s nullglob
	if [[ ! -d "$dir" ]]; then
		echo "ERROR: missing patch slice dir $dir"
		exit 1
	fi
	for p in "$dir"/*.patch; do
		if [[ "$label" == "v60 display (amdgpu)" ]] && [[ "$(basename "$p")" == drivers__gpu__drm__amd__amdgpu__ps4_bridge.c.patch ]] \
			&& [[ -f "$REL/kernel/baikal/0002e-crashniels-ps4-bridge-v60.patch" ]]; then
			echo "  ~ skip $(basename "$p") (use 0002e-crashniels-ps4-bridge-v60.patch)"
			continue
		fi
		if atv_patch_already_in_tree "$p"; then
			skipped=$((skipped + 1))
			continue
		fi
		if ! git -C "$DEPS" apply --check --whitespace=nowarn "$p" >/dev/null 2>&1; then
			skipped=$((skipped + 1))
			na=$((na + 1))
			echo "  ~ $(basename "$p") — N/A on this tree (context differs)"
			[[ "$strict" == 1 ]] && {
				git -C "$DEPS" apply --check --whitespace=nowarn "$p" 2>&1 | tail -3
				exit 1
			}
			continue
		fi
		if git -C "$DEPS" apply --whitespace=nowarn "$p"; then
			applied=$((applied + 1))
			[[ -n "${ATV_KERNEL_PATCH_VERBOSE:-}" ]] && echo "  + $(basename "$p")"
		else
			failed=$((failed + 1))
			echo "  ! $(basename "$p") — apply failed"
			[[ "$strict" == 1 ]] && exit 1
			skipped=$((skipped + 1))
		fi
	done
	shopt -u nullglob
	echo "$label: ${applied} applied, ${skipped} present/skip, ${na} N/A context, ${failed} apply failed"
	if [[ "$failed" -gt 0 ]]; then
		echo "ERROR: $label — $failed patch slice(s) failed after --check (corrupt or conflicting tree)"
		echo "  Set ATV_KERNEL_PATCH_VERBOSE=1 and re-run with ATV_KERNEL_FAST=0"
		exit 1
	fi
}

atv_kernel_early_boot_diag_present() {
	grep -q 'ATV early boot: setup_arch enter' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null \
		&& grep -q 'ATV early boot: start_kernel' "$DEPS/init/main.c" 2>/dev/null \
		&& grep -q 'ATV early boot: ps4 platform enter' "$DEPS/arch/x86/platform/ps4/ps4.c" 2>/dev/null \
		&& grep -q 'ATV early boot: baikal bpcie_probe' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null
}

atv_kernel_inject_early_boot_diag() {
	$PATCH_SKIP && atv_kernel_early_boot_diag_present && return 0
	local setup="$DEPS/arch/x86/kernel/setup.c"
	local ps4="$DEPS/arch/x86/platform/ps4/ps4.c" bpcie="$DEPS/drivers/ps4/ps4-bpcie.c" main="$DEPS/init/main.c"
	python3 - "$setup" "$main" "$ps4" "$bpcie" <<'PY'
import re
import sys
from pathlib import Path

E820_LOOP = (
	'\t{\n'
	'\t\tunsigned int ei;\n'
	'\t\tfor (ei = 0; ei < boot_params.e820_entries && ei < 128; ei++) {\n'
	'\t\t\tstruct boot_e820_entry *e = &boot_params.e820_table[ei];\n'
	'\t\t\tpr_alert("ATV e820[%u]: %016llx +%016llx type=%u\\n",\n'
	'\t\t\t\t  ei, (unsigned long long)e->addr,\n'
	'\t\t\t\t  (unsigned long long)e->size, (unsigned)e->type);\n'
	'\t\t}\n'
	'\t}\n'
)

def inject_setup(path: Path) -> bool:
	if not path.is_file():
		return False
	text = path.read_text()
	if 'ATV e820[' in text:
		return True
	marker = '\tpr_alert("ATV early boot: setup_arch enter\\n");\n'
	if marker in text:
		path.write_text(text.replace(marker, marker + E820_LOOP, 1))
		return True
	needle = 'void __init setup_arch(char **cmdline_p)\n{\n'
	if needle not in text:
		return False
	rep = needle + marker + E820_LOOP
	path.write_text(text.replace(needle, rep, 1))
	return True

def inject_main(path: Path) -> bool:
	if not path.is_file():
		return False
	text = path.read_text()
	if 'ATV early boot: start_kernel' in text:
		return True
	markers = (
		'asmlinkage __visible void __init __noreturn start_kernel(void)\n{',
		'void __init __noreturn start_kernel(void)\n{',
		'void start_kernel(void)\n{',
	)
	for needle in markers:
		if needle in text:
			rep = needle.replace('{\n', '{\n\tpr_alert("ATV early boot: start_kernel\\n");\n', 1)
			path.write_text(text.replace(needle, rep, 1))
			return True
	# Linux 6.15: attributes on the line above void start_kernel(void)
	m = re.search(
		r'(asmlinkage __visible[^\n]*\nvoid start_kernel\(void\)\n)\{',
		text,
	)
	if m:
		rep = m.group(1) + '{\n\tpr_alert("ATV early boot: start_kernel\\n");\n'
		path.write_text(text[: m.start()] + rep + text[m.end() :], 1)
		return True
	return False

def inject_ps4(path: Path) -> bool:
	if not path.is_file():
		return False
	text = path.read_text()
	if 'ATV early boot: ps4 platform enter' in text:
		return True
	needle = '\tpr_info("x86_ps4_early_setup: PS4 early setup\\n");\n'
	ins = needle + '\tpr_alert("ATV early boot: ps4 platform enter\\n");\n'
	if needle not in text:
		return False
	path.write_text(text.replace(needle, ins, 1))
	return True

def inject_bpcie(path: Path) -> bool:
	if not path.is_file():
		return False
	text = path.read_text()
	if 'ATV early boot: baikal bpcie_probe' in text:
		return True
	candidates = [
		'\tdev_dbg(&dev->dev, "bpcie_probe()\\n");\n\n\tret = pci_enable_device(dev);',
		'\tdev_dbg(&dev->dev, "bpcie_probe()\\n");\n\tret = pci_enable_device(dev);',
	]
	ins_block = (
		'\tdev_dbg(&dev->dev, "bpcie_probe()\\n");\n'
		'\tpr_alert("ATV early boot: baikal bpcie_probe (dev=%04x:%04x)\\n",\n'
		'\t\t dev->vendor, dev->device);\n\n'
		'\tret = pci_enable_device(dev);'
	)
	for needle in candidates:
		if needle in text:
			path.write_text(text.replace(needle, ins_block, 1))
			return True
	import re
	m = re.search(
		r'(\tdev_dbg\(&dev->dev, "bpcie_probe\(\)\\n"\);)\s*\n(\s*ret = pci_enable_device\(dev\);)',
		text,
	)
	if m:
		rep = (
			m.group(1)
			+ '\n\tpr_alert("ATV early boot: baikal bpcie_probe (dev=%04x:%04x)\\n",\n'
			+ '\t\t dev->vendor, dev->device);\n\n'
			+ m.group(2)
		)
		path.write_text(text[: m.start()] + rep + text[m.end() :], 1)
		return True
	return False

ok_setup = inject_setup(Path(sys.argv[1]))
ok_main = inject_main(Path(sys.argv[2]))
ok_ps4 = inject_ps4(Path(sys.argv[3]))
ok_bpcie = inject_bpcie(Path(sys.argv[4]))
if not ok_setup or not ok_main or not ok_ps4 or not ok_bpcie:
	raise SystemExit(
		f"early boot diag inject failed (setup={ok_setup} main={ok_main} ps4={ok_ps4} bpcie={ok_bpcie})"
	)
PY
	local main_c="$DEPS/init/main.c"
	if ! grep -q 'ATV early boot: start_kernel' "$main_c" 2>/dev/null; then
		python3 - "$main_c" <<'PY2'
import re, sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text()
if "ATV early boot: start_kernel" in text:
	raise SystemExit(0)
m = re.search(r"(asmlinkage __visible[^\n]*\nvoid start_kernel\(void\)\n)\{", text)
if not m and "void start_kernel(void)\n{" in text:
	text = text.replace(
		"void start_kernel(void)\n{",
		"void start_kernel(void)\n{\n\tpr_alert(\"ATV early boot: start_kernel\\n\");",
		1,
	)
elif m:
	rep = m.group(1) + "{\n\tpr_alert(\"ATV early boot: start_kernel\\n\");\n"
	text = text[: m.start()] + rep + text[m.end() :]
else:
	raise SystemExit(1)
path.write_text(text)
PY2
	fi
	atv_kernel_early_boot_diag_present || {
		echo "ERROR: early boot diagnostic markers missing after inject"
		echo "  need start_kernel in init/main.c, ps4 platform enter in arch/x86/platform/ps4/ps4.c,"
		echo "  baikal bpcie_probe in drivers/ps4/ps4-bpcie.c (tree layout may have changed)"
		exit 1
	}
	echo "early boot diag: present in tree"
}

atv_kernel_ps4_initrd_fixup_present() {
	grep -q 'ps4_android_kexec_high_initrd' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null \
		|| grep -q 'ps4_kexec_initrd_direct_map' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null \
		|| grep -q 'ps4_high_initrd_ok' "$DEPS/arch/x86/mm/initrd.c" 2>/dev/null
}

atv_kernel_head64_boot_marker_present() {
	grep -q 'ATV early boot: x86_64_start_reservations' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_head64_boot_marker() {
	$PATCH_SKIP && atv_kernel_head64_boot_marker_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV early boot: x86_64_start_reservations" in text:
	raise SystemExit(0)
old = "\tx86_early_init_platform_quirks();\n\n\tswitch (boot_params.hdr.hardware_subarch) {"
new = (
	"\tx86_early_init_platform_quirks();\n\n"
	'\tpr_alert("ATV early boot: x86_64_start_reservations subarch=%u\\n",\n'
	"\t\t boot_params.hdr.hardware_subarch);\n\n"
	"\tswitch (boot_params.hdr.hardware_subarch) {"
)
if old not in text:
	raise SystemExit("head64 quirks/switch anchor not found")
path.write_text(text.replace(old, new, 1))
print("injected head64 reservation marker")
PY
}

# 0002p targets removed arch/x86/mm/initrd.c on crashniels 6.15 — logic lives in setup.c.
atv_kernel_inject_ps4_initrd_fixup() {
	$PATCH_SKIP && atv_kernel_ps4_initrd_fixup_present && return 0
	local mm="$DEPS/arch/x86/mm/initrd.c"
	local setup="$DEPS/arch/x86/kernel/setup.c"
	if [[ -f "$mm" ]]; then
		python3 - "$mm" <<'PY'
import re, sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4_high_initrd_ok" in text:
	raise SystemExit(0)
if "#include <asm/setup.h>" not in text:
	text = text.replace("#include <linux/memblock.h>\n", "#include <linux/memblock.h>\n#include <asm/setup.h>\n", 1)
helper = """
/* PS4 kexec: Android initramfs at ~0x86MB — do not drop rdinit when subarch is PS4. */
static bool __init ps4_high_initrd_ok(unsigned long start)
{
\treturn boot_params.hdr.hardware_subarch == X86_SUBARCH_PS4 &&
\t       start > boot_params.hdr.initrd_addr_max;
}

"""
m = re.search(r"\nvoid __init reserve_initrd\(void\)\n", text)
if not m:
	raise SystemExit("reserve_initrd not found in mm/initrd.c")
text = text[: m.start()] + "\n" + helper + text[m.start() + 1 :]
old = re.search(r"if \(start > boot_params\.hdr\.initrd_addr_max\) \{", text)
if old:
	text = text[: old.start()] + (
		"if (start > boot_params.hdr.initrd_addr_max && !ps4_high_initrd_ok(start)) {"
	) + text[old.end() :]
if "ATV early boot: reserve_initrd" not in text:
	text = text.replace(
		"void __init reserve_initrd(void)\n{\n",
		'void __init reserve_initrd(void)\n{\n\tpr_alert("ATV early boot: reserve_initrd\\n");\n',
		1,
	)
path.write_text(text)
print("injected ps4_high_initrd_ok into", path)
PY
	elif [[ -f "$setup" ]]; then
		python3 - "$setup" <<'PY'
import re, sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4_android_kexec_high_initrd" in text:
	raise SystemExit(0)
if "#include <asm/setup.h>" not in text:
	text = text.replace(
		"#include <linux/memblock.h>\n",
		"#include <linux/memblock.h>\n#include <asm/setup.h>\n",
		1,
	)
old = re.search(
	r"\t/\* ps4_kexec_initrd_direct_map:.*?return;\n\t}\n\n",
	text,
	re.DOTALL,
)
if old:
	text = text[: old.start()] + text[old.end() :]
helper = """
/* PS4 Android kexec: initramfs staged ~0x86MB — never relocate_initrd(). */
static bool __init ps4_android_kexec_high_initrd(u64 image, u64 size)
{
\treturn image && size &&
\t       image >= 0x01000000ULL && image < 0x100000000ULL &&
\t       (boot_params.hdr.hardware_subarch == X86_SUBARCH_PS4 ||
\t        boot_params.hdr.type_of_loader == 0xd0);
}

static void __init ps4_android_map_high_initrd(u64 image, u64 size)
{
\tinitrd_start = (unsigned long)(image + PAGE_OFFSET);
\tinitrd_end = initrd_start + size;
\tpr_alert("ATV early boot: ps4 high initrd %#012llx size %#010llx\\n",
\t\t image, (unsigned long long)size);
}

"""
anchor_fn = re.search(r"static u64 __init get_ramdisk_size\(void\)\n\{", text)
if not anchor_fn:
	raise SystemExit("get_ramdisk_size not found in setup.c")
end = text.find("\n}", anchor_fn.end())
if end < 0:
	raise SystemExit("get_ramdisk_size body not found")
text = text[: end + 2] + "\n" + helper + text[end + 2 :]
marker = '\tpr_alert("ATV early boot: reserve_initrd\\n");\n'
for fn in ("early_reserve_initrd", "reserve_initrd"):
	pat = rf"(static void __init {fn}\(void\)\n\{{)"
	m = re.search(pat, text)
	if m and marker not in text[m.end() : m.end() + 240]:
		text = text[: m.end()] + "\n" + marker + text[m.end() :]
relocate = re.search(r"static void __init relocate_initrd\(void\)\n\{", text)
if not relocate:
	raise SystemExit("relocate_initrd not found")
rel_body = """
\t/* Skip broken relocate for kexec-loaded high initrd (Copy RAMDISK failed). */
\t{
\t\tu64 image = get_ramdisk_image();
\t\tu64 size = get_ramdisk_size();
\t\tif (ps4_android_kexec_high_initrd(image, size)) {
\t\t\tps4_android_map_high_initrd(image, size);
\t\t\treturn;
\t\t}
\t}

"""
if "Skip broken relocate for kexec-loaded high initrd" not in text:
	text = text[: relocate.end()] + "\n" + rel_body + text[relocate.end() :]
direct = """
\tif (ps4_android_kexec_high_initrd(ramdisk_image, ramdisk_size)) {
\t\tps4_android_map_high_initrd(ramdisk_image, ramdisk_size);
\t\treturn;
\t}

"""
anchor = (
	'\tprintk(KERN_INFO "RAMDISK: [mem %#010llx-%#010llx]\\n", ramdisk_image,\n'
	"\t\t\tramdisk_end - 1);\n\n\tif (pfn_range_is_mapped(PFN_DOWN(ramdisk_image),"
)
if anchor not in text:
	raise SystemExit("reserve_initrd RAMDISK anchor not found")
text = text.replace(
	anchor,
	'\tprintk(KERN_INFO "RAMDISK: [mem %#010llx-%#010llx]\\n", ramdisk_image,\n'
	"\t\t\tramdisk_end - 1);\n\n"
	+ direct
	+ "if (pfn_range_is_mapped(PFN_DOWN(ramdisk_image),",
	1,
)
path.write_text(text)
print("injected PS4 high-initrd (reserve + relocate) into", path)
PY
	else
		echo "ERROR: no arch/x86/mm/initrd.c or arch/x86/kernel/setup.c under $DEPS"
		exit 1
	fi
	atv_kernel_ps4_initrd_fixup_present || {
		echo "ERROR: initrd boot markers missing after inject"
		exit 1
	}
}

baikal_southbridge_msi_present() {
	grep -q 'bpcie_config_msi' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null \
		&& grep -q 'BPCIE_REG_MSI_CONTROL' "$DEPS/drivers/ps4/baikal.h" 2>/dev/null
}

baikal_icc_poll_present() {
	grep -q 'usleep_range(500, 1000)' "$DEPS/drivers/ps4/ps4-bpcie-icc.c" 2>/dev/null
}

# Call after patch phase (and on fast-path repair). Aborts with a single checklist.
atv_kernel_assert_baikal_policy() {
	local missing=()
	baikal_icc_poll_present || missing+=("ICC STATUS poll (0002l)")
	baikal_southbridge_msi_present || missing+=("southbridge MSI v60 (bpcie_config_msi)")
	grep -q 'ps4_acpi_sci_irq_alloc' "$DEPS/arch/x86/platform/ps4/ps4.c" 2>/dev/null \
		|| missing+=("ACPI SCI (0002a)")
	grep -q 'ps4_bridge_mode_fixup' "$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c" 2>/dev/null \
		|| missing+=("ps4_bridge v60 (0002e)")
	atv_kernel_early_boot_diag_present || missing+=("early boot diag inject")
	atv_kernel_ps4_initrd_fixup_present || missing+=("PS4 initrd direct-map (setup.c)")
	atv_kernel_head64_boot_marker_present || missing+=("head64 start_reservations marker")
	if ((${#missing[@]} > 0)); then
		echo "ERROR: Baikal kernel policy incomplete — missing:"
		printf '  - %s\n' "${missing[@]}"
		echo "  Run: ATV_KERNEL_FAST=0 bash scripts/android-tv-kernel-docker-run.sh"
		echo "  Or validate only: bash scripts/android-tv-kernel-patches-validate.sh"
		exit 1
	fi
}

# Syntax-only check (no kernel tree): reject empty/corrupt unified diffs before Docker.
atv_kernel_lint_patch_files() {
	local rel="${1:-$REL}"
	PYTHONPATH="$ROOT/releases/release-1.0" python3 - "$rel" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]) / "kernel"
errors: list[str] = []

for path in sorted(root.rglob("*.patch")):
    text = path.read_text(errors="replace")
    if not text.strip():
        errors.append(f"{path}: empty")
        continue
    if "diff --git " not in text and not re.search(r"^---\s", text, re.M):
        errors.append(f"{path}: not a unified diff (no diff --git or --- line)")
        continue
    if re.search(r"^<<<<<<<", text, re.M):
        errors.append(f"{path}: git conflict markers")
        continue
    for i, line in enumerate(text.splitlines(), 1):
        if line.startswith("@@ ") and not re.match(r"^@@ -\d+(,\d+)? \+\d+(,\d+)? @@", line):
            if "@@" in line[3:]:
                pass  # file path in hunk context
            else:
                errors.append(f"{path}:{i}: malformed hunk header: {line[:60]}")

if errors:
    print("PATCH LINT FAILED:", file=sys.stderr)
    for e in errors:
        print(f"  {e}", file=sys.stderr)
    sys.exit(1)
print(f"PATCH LINT OK ({len(list(root.rglob('*.patch')))} files)")
PY
}