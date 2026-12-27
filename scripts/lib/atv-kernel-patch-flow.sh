# shellcheck shell=bash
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
	atv_kernel_early_boot_diag_present && return 0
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
	atv_kernel_head64_boot_marker_present && return 0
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
	atv_kernel_ps4_initrd_fixup_present && return 0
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

atv_kernel_ps4_mtrr_skip_present() {
	grep -q 'ps4 skip mtrr_trim_uncached_memory' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null
}

atv_kernel_inject_ps4_mtrr_skip() {
	atv_kernel_ps4_mtrr_skip_present && return 0
	local setup="$DEPS/arch/x86/kernel/setup.c"
	[[ -f "$setup" ]] || return 0
	python3 - "$setup" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4 skip mtrr_trim_uncached_memory" in text:
	raise SystemExit(0)
if "#include <asm/setup.h>" not in text:
	text = text.replace(
		"#include <linux/memblock.h>\n",
		"#include <linux/memblock.h>\n#include <asm/setup.h>\n",
		1,
	)
old = (
	"\t/* update e820 for memory not covered by WB MTRRs */\n"
	"\tcache_bp_init();\n"
	"\tif (mtrr_trim_uncached_memory(max_pfn))\n"
	"\t\tmax_pfn = e820__end_of_ram_pfn();\n"
)
new = (
	"\t/* update e820 for memory not covered by WB MTRRs */\n"
	"\tcache_bp_init();\n"
	"\t/* Kexec already programmed MTRRs (VRAM UC); trimming breaks Baikal Pro maps. */\n"
	"\tif (boot_params.hdr.hardware_subarch == X86_SUBARCH_PS4) {\n"
	'\t\tpr_alert("ATV early boot: ps4 skip mtrr_trim_uncached_memory\\n");\n'
	"\t} else if (mtrr_trim_uncached_memory(max_pfn)) {\n"
	"\t\tmax_pfn = e820__end_of_ram_pfn();\n"
	"\t}\n"
)
if old not in text:
	raise SystemExit("mtrr_trim anchor not found in setup.c")
path.write_text(text.replace(old, new, 1))
print("injected PS4 mtrr_trim skip into", path)
PY
}

atv_kernel_initramfs_diag_present() {
	grep -q 'ATV early boot: unpack_kexec_initrd' "$DEPS/init/initramfs.c" 2>/dev/null
}

atv_kernel_inject_initramfs_diag() {
	atv_kernel_initramfs_diag_present && return 0
	local initramfs="$DEPS/init/initramfs.c"
	[[ -f "$initramfs" ]] || return 0
	python3 - "$initramfs" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV early boot: unpack_kexec_initrd" in text:
	raise SystemExit(0)
old = "\terr = unpack_to_rootfs((char *)initrd_start, initrd_end - initrd_start);\n"
ins = (
	'\tif (initrd_start && initrd_end > initrd_start) {\n'
	'\t\tpr_alert("ATV early boot: unpack_kexec_initrd %#012lx bytes %lu\\n",\n'
	'\t\t\t  (unsigned long)initrd_start,\n'
	'\t\t\t  (unsigned long)(initrd_end - initrd_start));\n'
	'\t}\n'
	"\terr = unpack_to_rootfs((char *)initrd_start, initrd_end - initrd_start);\n"
)
if old not in text:
	raise SystemExit("initrd unpack anchor not found in initramfs.c")
path.write_text(text.replace(old, ins, 1))
print("injected initramfs unpack diag into", path)
PY
}

atv_kernel_setup_arch_done_present() {
	grep -q 'ATV early boot: setup_arch done' "$DEPS/init/main.c" 2>/dev/null
}

atv_kernel_inject_setup_arch_done() {
	atv_kernel_setup_arch_done_present && return 0
	local main="$DEPS/init/main.c"
	[[ -f "$main" ]] || return 0
	python3 - "$main" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV early boot: setup_arch done" in text:
	raise SystemExit(0)
old = "\tsetup_arch(&command_line);\n"
new = (
	"\tsetup_arch(&command_line);\n"
	'\tpr_alert("ATV early boot: setup_arch done\\n");\n'
)
if old not in text:
	raise SystemExit("setup_arch call not found in main.c")
path.write_text(text.replace(old, new, 1))
print("injected setup_arch done marker into", path)
PY
}

atv_kernel_b162_early_path_present() {
	grep -q 'ATV early boot: x86_64_start_kernel enter' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null \
		&& grep -q 'ATV early boot: init_mem_mapping enter' "$DEPS/arch/x86/mm/init.c" 2>/dev/null
}

atv_kernel_inject_head64_start_kernel_markers() {
	grep -q 'ATV early boot: x86_64_start_kernel enter' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV early boot: x86_64_start_kernel enter" in text:
	raise SystemExit(0)
entry = "asmlinkage __visible void __init __noreturn x86_64_start_kernel(char * real_mode_data)\n{"
if entry not in text:
	raise SystemExit("x86_64_start_kernel entry not found")
text = text.replace(
	entry,
	entry + '\n\tprintk(KERN_ALERT "ATV early boot: x86_64_start_kernel enter\\n");\n',
	1,
)
old = "\tstart_kernel();\n}\n\n/*\n * Data structures and code used for IDT setup"
new = (
	'\tprintk(KERN_ALERT "ATV early boot: before start_kernel subarch=%u\\n",\n'
	"\t       boot_params.hdr.hardware_subarch);\n"
	"\tstart_kernel();\n}\n\n/*\n * Data structures and code used for IDT setup"
)
if old not in text:
	raise SystemExit("start_kernel() anchor in head64 not found")
path.write_text(text.replace(old, new, 1))
print("injected head64 x86_64_start_kernel markers")
PY
}

atv_kernel_inject_compressed_boot_markers() {
	grep -q 'ATV extract_kernel enter' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV extract_kernel enter" in text:
	raise SystemExit(0)
old = 'asmlinkage __visible void *extract_kernel(void *rmode, unsigned char *output)\n{'
if old not in text:
	raise SystemExit("extract_kernel not found")
text = text.replace(
	old,
	old + '\n\tdebug_putstr("ATV extract_kernel enter\\n");\n',
	1,
)
old2 = "\tentry_offset = decompress_kernel(output, virt_addr, error);\n"
ins = (
	'\tdebug_putstr("ATV extract_kernel before decompress\\n");\n'
	"\tentry_offset = decompress_kernel(output, virt_addr, error);\n"
	'\tdebug_putstr(entry_offset ? "ATV extract_kernel decompress ok\\n" : "ATV extract_kernel decompress fail\\n");\n'
)
if old2 not in text:
	raise SystemExit("decompress_kernel call not found")
text = text.replace(old2, ins, 1)
path.write_text(text)
print("injected compressed extract_kernel markers")
PY
}

atv_kernel_inject_ps4_safe_mem_mapping() {
	grep -qE 'ps4 init_mem_mapping (safe|arena)' "$DEPS/arch/x86/mm/init.c" 2>/dev/null && return 0
	local init_mm="$DEPS/arch/x86/mm/init.c"
	[[ -f "$init_mm" ]] || return 0
	python3 - "$init_mm" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4 init_mem_mapping safe" in text:
	raise SystemExit(0)
if "#include <asm/setup.h>" not in text:
	if "#include <linux/pfn.h>\n" in text:
		text = text.replace("#include <linux/pfn.h>\n", "#include <linux/pfn.h>\n#include <asm/setup.h>\n", 1)
	else:
		text = text.replace("#include <linux/init.h>\n", "#include <linux/init.h>\n#include <asm/setup.h>\n", 1)
old = "void __init init_mem_mapping(void)\n{\n\tunsigned long end;\n"
new = (
	"void __init init_mem_mapping(void)\n{\n"
	"\tunsigned long end;\n"
	'\tpr_alert("ATV early boot: init_mem_mapping enter\\n");\n'
)
if old not in text:
	raise SystemExit("init_mem_mapping header not found")
text = text.replace(old, new, 1)
cap = (
	"#ifdef CONFIG_X86_64\n"
	"\tend = max_pfn << PAGE_SHIFT;\n"
	"#else\n"
)
cap_new = (
	"#ifdef CONFIG_X86_64\n"
	"\tend = max_pfn << PAGE_SHIFT;\n"
	"\tif (boot_params.hdr.hardware_subarch == X86_SUBARCH_PS4) {\n"
	"\t\tunsigned long low_end = (unsigned long)max_low_pfn << PAGE_SHIFT;\n"
	'\t\tpr_alert("ATV early boot: ps4 init_mem_mapping safe cap %#lx -> %#lx\\n",\n'
	"\t\t\t  end, low_end);\n"
	"\t\tend = low_end;\n"
	"\t}\n"
	"#else\n"
)
if cap not in text:
	raise SystemExit("init_mem_mapping end= max_pfn anchor not found")
text = text.replace(cap, cap_new, 1)
old_memtest = "\tearly_memtest(0, max_pfn_mapped << PAGE_SHIFT);\n}\n"
new_memtest = (
	"\tif (boot_params.hdr.hardware_subarch != X86_SUBARCH_PS4)\n"
	"\t\tearly_memtest(0, max_pfn_mapped << PAGE_SHIFT);\n"
	"\telse\n"
	'\t\tpr_alert("ATV early boot: ps4 skip early_memtest\\n");\n'
	"}\n"
)
if old_memtest not in text:
	raise SystemExit("early_memtest anchor not found")
text = text.replace(old_memtest, new_memtest, 1)
path.write_text(text)
print("injected PS4 safe init_mem_mapping into", path)
PY
}

atv_kernel_inject_b162_early_boot_path() {
	atv_kernel_inject_head64_start_kernel_markers
	atv_kernel_inject_compressed_boot_markers
	atv_kernel_inject_ps4_safe_mem_mapping
}

atv_kernel_ps4_kexec_memblock_reserve_present() {
	grep -q 'ps4 kexec memblock reserve' "$DEPS/arch/x86/kernel/setup.c" 2>/dev/null
}

atv_kernel_inject_ps4_kexec_memblock_reserve() {
	atv_kernel_ps4_kexec_memblock_reserve_present && return 0
	local setup="$DEPS/arch/x86/kernel/setup.c"
	[[ -f "$setup" ]] || return 0
	python3 - "$setup" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4 kexec memblock reserve" in text:
	raise SystemExit(0)
if "#include <linux/memblock.h>" not in text:
	text = text.replace(
		"#include <linux/init.h>\n",
		"#include <linux/init.h>\n#include <linux/memblock.h>\n",
		1,
	)
if "#include <asm/setup.h>" not in text:
	text = text.replace(
		"#include <linux/memblock.h>\n",
		"#include <linux/memblock.h>\n#include <asm/setup.h>\n",
		1,
	)
fn = """
static void __init ps4_kexec_memblock_reserve(void)
{
\tu64 img, img_sz, rd, rd_sz;

\tif (boot_params.hdr.hardware_subarch != X86_SUBARCH_PS4)
\t\treturn;
\tif (boot_params.hdr.type_of_loader != 0xd0)
\t\treturn;
\timg = 0x06000000ULL;
\timg_sz = boot_params.hdr.init_size;
\tif (!img_sz)
\t\timg_sz = 0x02000000ULL;
\tmemblock_reserve(img, img_sz);
\trd = boot_params.ext_ramdisk_image;
\trd_sz = boot_params.ext_ramdisk_size;
\tif (!rd)
\t\trd = boot_params.hdr.ramdisk_image;
\tif (!rd_sz)
\t\trd_sz = boot_params.hdr.ramdisk_size;
\tif (rd && rd_sz)
\t\tmemblock_reserve(rd, rd_sz);
\tpr_alert("ATV early boot: ps4 kexec memblock reserve kernel %#llx+%#llx initrd %#llx+%#llx\\n",
\t\t  img, img_sz, rd, rd_sz);
}

"""
needle = "void __init setup_arch(char **cmdline_p)\n{\n"
if needle not in text:
	raise SystemExit("setup_arch not found for memblock reserve")
text = text.replace(needle, fn + needle, 1)
hooks = [
	"\tmax_pfn = e820__end_of_ram_pfn();\n",
	"\tmax_pfn = e820__end_of_ram_pfn()\n",
	"\tmemory_setup();\n",
]
for h in hooks:
	if h in text and "ps4_kexec_memblock_reserve();" not in text:
		text = text.replace(h, h + "\tps4_kexec_memblock_reserve();\n", 1)
		break
else:
	if 'ATV early boot: setup_arch enter' in text:
		text = text.replace(
			'pr_alert("ATV early boot: setup_arch enter\\n");\n',
			'pr_alert("ATV early boot: setup_arch enter\\n");\n\tps4_kexec_memblock_reserve();\n',
			1,
		)
	else:
		raise SystemExit("no hook for ps4_kexec_memblock_reserve")
path.write_text(text)
print("injected PS4 kexec memblock reserve into", path)
PY
}

atv_kernel_ps4_init_mem_arena_present() {
	grep -q 'ps4 init_mem_mapping arena' "$DEPS/arch/x86/mm/init.c" 2>/dev/null \
		|| grep -q 'init_mem_mapping arena end=' "$DEPS/arch/x86/mm/init.c" 2>/dev/null
}

atv_kernel_inject_ps4_init_mem_arena_end() {
	atv_kernel_ps4_init_mem_arena_present && return 0
	local init_mm="$DEPS/arch/x86/mm/init.c"
	[[ -f "$init_mm" ]] || return 0
	python3 - "$init_mm" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4 init_mem_mapping arena" in text:
	raise SystemExit(0)
old_simple = (
	"\t\tunsigned long low_end = (unsigned long)max_low_pfn << PAGE_SHIFT;\n"
	'\t\tpr_alert("ATV early boot: ps4 init_mem_mapping safe cap %#lx -> %#lx\\n",\n'
	"\t\t\t  end, low_end);\n"
	"\t\tend = low_end;\n"
)
new_arena = (
	"\t\tunsigned long low_end = (unsigned long)max_low_pfn << PAGE_SHIFT;\n"
	"\t\tunsigned long rd = (unsigned long)boot_params.ext_ramdisk_image;\n"
	"\t\tunsigned long rd_len = (unsigned long)boot_params.ext_ramdisk_size;\n"
	"\t\tunsigned long arena_end = 0x09000000UL;\n"
	"\t\tif (!rd)\n"
	"\t\t\trd = boot_params.hdr.ramdisk_image;\n"
	"\t\tif (!rd_len)\n"
	"\t\t\trd_len = boot_params.hdr.ramdisk_size;\n"
	"\t\tif (rd && rd_len)\n"
	"\t\t\tarena_end = (rd + rd_len + 0x1fffffUL) & ~0x1fffffUL;\n"
	"\t\tif (arena_end < low_end)\n"
	"\t\t\tarena_end = low_end;\n"
	"\t\tend = arena_end;\n"
	'\t\tpr_alert("ATV early boot: ps4 init_mem_mapping arena end=%#lx (rd %#lx+%#lx cap was %#lx)\\n",\n'
	"\t\t\t  end, rd, rd_len, low_end);\n"
)
if old_simple in text:
	path.write_text(text.replace(old_simple, new_arena, 1))
	print("upgraded PS4 init_mem_mapping to kexec arena end")
	raise SystemExit(0)
if "ps4 init_mem_mapping safe" not in text:
	raise SystemExit("init_mem_mapping PS4 cap missing — run b162 inject first")
raise SystemExit("PS4 init_mem cap block not found for arena upgrade")
PY
}

atv_kernel_inject_head64_early_printk() {
	grep -q 'early_printk("ATV early boot: x86_64_start_kernel' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if 'early_printk("ATV early boot: x86_64_start_kernel' in text:
	raise SystemExit(0)
entry = "asmlinkage __visible void __init __noreturn x86_64_start_kernel(char * real_mode_data)\n{"
if entry not in text:
	raise SystemExit("x86_64_start_kernel entry not found")
text = text.replace(
	entry,
	entry + '\n\tearly_printk("ATV early boot: x86_64_start_kernel\\n");\n',
	1,
)
path.write_text(text)
print("injected head64 early_printk")
PY
}

atv_kernel_inject_compressed_subarch_diag() {
	grep -q 'ATV extract_kernel subarch' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ATV extract_kernel subarch" in text:
	raise SystemExit(0)
markers = [
	'\tdebug_putstr("ATV extract_kernel enter\\n");\n',
	"asmlinkage __visible void *extract_kernel(void *rmode, unsigned char *output)\n{",
]
ins = '\tdebug_putstr("ATV extract_kernel subarch prep\\n");\n'
for needle in markers:
	if needle in text:
		path.write_text(text.replace(needle, needle + ins, 1))
		print("injected compressed subarch prep marker")
		raise SystemExit(0)
print("OPTIONAL: compressed subarch prep — no extract_kernel anchor")
PY
}

atv_kernel_ps4_kexec_subarch_relax_present() {
	grep -q 'ATV kexec subarch relax' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null \
		|| grep -q 'ATV kexec subarch relax' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_ps4_kexec_subarch_relax() {
	atv_kernel_ps4_kexec_subarch_relax_present && return 0
	python3 - "$DEPS" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
mark = "/* ATV kexec subarch relax */\n"
changed = 0

for rel in (
	"arch/x86/boot/compressed/misc.c",
	"arch/x86/boot/compressed/misc.h",
	"arch/x86/kernel/head64.c",
):
	path = root / rel
	if not path.is_file():
		continue
	text = path.read_text()
	if "ATV kexec subarch relax" in text:
		continue
	orig = text
	needle1 = (
		"\tif (boot_params->hdr.hardware_subarch != x86_hardware_subarch ||\n"
		"\t    boot_params->hdr.hardware_subarch != X86_SUBARCH_PS4)"
	)
	rep1 = (
		mark
		+ "\tif (boot_params->hdr.type_of_loader != 0xd0 &&\n"
		"\t    (boot_params->hdr.hardware_subarch != x86_hardware_subarch ||\n"
		"\t     boot_params->hdr.hardware_subarch != X86_SUBARCH_PS4))"
	)
	if needle1 in text:
		text = text.replace(needle1, rep1, 1)
	needle2 = "if (boot_params->hdr.hardware_subarch != x86_hardware_subarch)"
	if needle2 in text and "type_of_loader != 0xd0" not in text:
		text = text.replace(
			needle2,
			"if (boot_params->hdr.type_of_loader != 0xd0 &&\n"
			"\t    boot_params->hdr.hardware_subarch != x86_hardware_subarch)",
			1,
		)
	if text != orig:
		path.write_text(text)
		print("injected kexec subarch relax into", path)
		changed += 1
misc = root / "arch/x86/boot/compressed/misc.c"
if changed == 0 and misc.is_file() and "ATV kexec subarch relax" not in misc.read_text():
	needle = "asmlinkage __visible void *extract_kernel(void *rmode, unsigned char *output)\n{"
	if needle in misc.read_text():
		text = misc.read_text().replace(
			needle,
			needle + "\n" + mark + "\t/* b165: no strict subarch gate in this tree */",
			1,
		)
		misc.write_text(text)
		print("marked extract_kernel for b165 (no strict subarch check present)")
PY
}

atv_kernel_ps4_b165_init_mem_present() {
	grep -q 'ps4 b165 init_mem end' "$DEPS/arch/x86/mm/init.c" 2>/dev/null
}

atv_kernel_inject_b165_init_mem_no_shrink() {
	atv_kernel_ps4_b165_init_mem_present && return 0
	local init_mm="$DEPS/arch/x86/mm/init.c"
	[[ -f "$init_mm" ]] || return 0
	python3 - "$init_mm" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "ps4 b165 init_mem end" in text:
	raise SystemExit(0)
old = (
	"\t\tif (arena_end < low_end)\n"
	"\t\t\tarena_end = low_end;\n"
	"\t\tend = arena_end;\n"
)
new = (
	"\t\tend = max(end, arena_end);\n"
	"\t\tif (boot_params.hdr.type_of_loader == 0xd0)\n"
	"\t\t\tend = max(end, 0x09000000UL);\n"
	'\t\tpr_alert("ATV early boot: ps4 b165 init_mem end=%#lx (arena %#lx)\\n",\n'
	"\t\t\t  end, arena_end);\n"
)
if old in text:
	path.write_text(text.replace(old, new, 1))
	print("upgraded PS4 init_mem_mapping to b165 no-shrink")
	raise SystemExit(0)
raise SystemExit("b165 init_mem arena tail not found — apply b163 arena first")
PY
}

atv_kernel_inject_b165_kexec_decompress() {
	atv_kernel_inject_ps4_kexec_subarch_relax
	atv_kernel_inject_b165_init_mem_no_shrink
}

atv_kernel_ps4_b166_decompress_harden_present() {
	grep -q 'ps4 kexec decompress harden' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b166_kexec_decompress_harden() {
	atv_kernel_ps4_b166_decompress_harden_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" "$head" <<'PY'
import sys
from pathlib import Path

misc, head = Path(sys.argv[1]), Path(sys.argv[2])
mark = "/* ps4 kexec decompress harden */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
changed = 0
tdx = "\tearly_tdx_detect();\n\n\tearly_sev_detect();"
if tdx in text and "type_of_loader != 0xd0" not in text[text.find(tdx) - 80 : text.find(tdx) + len(tdx) + 80]:
	text = text.replace(
		tdx,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0) {\n"
		"\t\tearly_tdx_detect();\n"
		"\t\tearly_sev_detect();\n"
		"\t}\n",
		1,
	)
	changed += 1
unacc = (
	"\tif (init_unaccepted_memory()) {\n"
	"\t\tdebug_putstr(\"Accepting memory... \");\n"
	"\t\taccept_memory(__pa(output), needed_size);\n"
	"\t}\n"
)
if unacc in text:
	text = text.replace(
		unacc,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0 &&\n"
		"\t    init_unaccepted_memory()) {\n"
		"\t\tdebug_putstr(\"Accepting memory... \");\n"
		"\t\taccept_memory(__pa(output), needed_size);\n"
		"\t}\n",
		1,
	)
	changed += 1
if changed:
	misc.write_text(text)
	print("injected ps4 kexec decompress harden into misc.c")
else:
	raise SystemExit("b166: misc.c decompress harden anchors not found")
if head.is_file():
	ht = head.read_text()
	tdx_call = "\t/* Needed before cc_platform_has() can be used for TDX */\n\ttdx_early_init();\n"
	if tdx_call in ht and "kexec skip tdx" not in ht:
		ht = ht.replace(
			tdx_call,
			mark
			+ "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"
			"\t\ttdx_early_init();\n",
			1,
		)
		head.write_text(ht)
		print("injected ps4 kexec skip tdx_early_init into head64.c")
PY
}

atv_kernel_ps4_b167_kexec_kaslr_present() {
	grep -q 'ps4 kexec kaslr off' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b167_kexec_kaslr_off() {
	atv_kernel_ps4_b167_kexec_kaslr_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec kaslr off */\n"
text = misc.read_text()
text = text.replace(
	"boot_params_ptr->hdr.loadflags &= ~LOADED_HIGH;",
	"boot_params_ptr->hdr.loadflags &= ~0x01;",
)
text = text.replace(
	"boot_params_ptr->hdr.xloadflags &= ~XLF_KASLR;",
	"boot_params_ptr->hdr.xloadflags &= ~(1U << 11);",
)
if mark in text and "~(1U << 11)" in text:
	misc.write_text(text)
	raise SystemExit(0)
needles = (
	"boot_params_ptr = rmode;\n",
	"\tboot_params_ptr = rmode;\n",
)
ins = (
	mark
	+ "\tif (boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
	"\t\tboot_params_ptr->hdr.loadflags &= ~0x01;\n"
	"\t\tboot_params_ptr->hdr.xloadflags &= ~(1U << 11);\n"
	"\t\tdebug_putstr(\"ATV kexec kaslr off\\n\");\n"
	"\t}\n"
)
for needle in needles:
	if needle in text:
		misc.write_text(text.replace(needle, needle + ins, 1))
		print("injected ps4 kexec kaslr off into misc.c")
		raise SystemExit(0)
raise SystemExit("b167: boot_params_ptr = rmode anchor not found in misc.c")
PY
}

atv_kernel_ps4_b169_kexec_no_kaslr_reloc_present() {
	grep -q 'ps4 kexec skip choose_random_location' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_ps4_b170_kexec_decompress_min_present() {
	grep -q 'ps4 kexec decompress min' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_ps4_b171_kexec_skip_console_init_present() {
	grep -q 'ps4 kexec skip console_init' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_ps4_b175_kexec_decompress_fixup_present() {
	grep -q 'ps4 kexec decompress debug' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_ps4_b177_kexec_skip_verify_cpu_present() {
	grep -q 'ps4 kexec skip verify_cpu' "$DEPS/arch/x86/boot/compressed/head_64.S" 2>/dev/null
}

atv_kernel_ps4_b178_kexec_skip_load_ucode_present() {
	grep -q 'ps4 kexec skip load_ucode' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

# 0002o: ps4_bridge / asm/ps4.h prototype warnings (CONFIG_DRM_AMDGPU=m).
atv_kernel_ps4_bridge_prototypes_present() {
	[[ -f "$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.h" ]] \
		&& grep -q '#include "ps4_bridge.h"' "$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c" 2>/dev/null \
		&& grep -q '^struct pci_dev;' "$DEPS/arch/x86/include/asm/ps4.h" 2>/dev/null \
		&& grep -q '^static void ps4_bridge_mode_set' "$DEPS/drivers/gpu/drm/amd/amdgpu/ps4_bridge.c" 2>/dev/null
}

atv_kernel_inject_ps4_bridge_prototypes() {
	atv_kernel_ps4_bridge_prototypes_present && {
		echo "0002o: ps4_bridge prototypes already clean"
		return 0
	}
	# Prefer unified diff when the tree still matches; otherwise idempotent inject.
	local patch="$REL/kernel/baikal/0002o-crashniels-ps4-bridge-prototypes-warnings.patch"
	if [[ -f "$patch" ]] && ! atv_kernel_ps4_bridge_prototypes_present; then
		if atv_patch_already_in_tree "$patch" 2>/dev/null; then
			echo "0002o: already in kernel tree"
			return 0
		fi
		if git -C "$DEPS" apply --check --whitespace=nowarn "$patch" >/dev/null 2>&1; then
			atv_kernel_apply_patch "$patch"
			atv_kernel_ps4_bridge_prototypes_present && return 0
		fi
	fi
	python3 - "$DEPS" <<'PY'
import re
import sys
from pathlib import Path

deps = Path(sys.argv[1])
header = deps / "drivers/gpu/drm/amd/amdgpu/ps4_bridge.h"
header.write_text(
    "/* SPDX-License-Identifier: GPL-2.0 */\n"
    "/*\n"
    " * Panasonic MN86471A DP->HDMI bridge (PS4 Aeolia/Baikal ICC)\n"
    " *\n"
    " * Shared prototypes for amdgpu connector/encoder hooks. Included by\n"
    " * ps4_bridge.c so -Wmissing-prototypes stays clean under CONFIG_DRM_AMDGPU=m.\n"
    " */\n"
    "#ifndef _AMDGPU_PS4_BRIDGE_H_\n"
    "#define _AMDGPU_PS4_BRIDGE_H_\n"
    "\n"
    "#include <drm/drm_connector.h>\n"
    "#include <drm/drm_modes.h>\n"
    "\n"
    "struct drm_encoder;\n"
    "\n"
    "void ps4_bridge_probe_lane_status(const char *tag);\n"
    "int ps4_bridge_get_modes(struct drm_connector *connector);\n"
    "enum drm_connector_status ps4_bridge_detect(struct drm_connector *connector,\n"
    "					    bool force);\n"
    "enum drm_mode_status ps4_bridge_mode_valid(struct drm_connector *connector,\n"
    "					   const struct drm_display_mode *mode);\n"
    "int ps4_bridge_register(struct drm_connector *connector,\n"
    "			struct drm_encoder *encoder);\n"
    "\n"
    "#endif /* _AMDGPU_PS4_BRIDGE_H_ */\n"
)

ps4h = deps / "arch/x86/include/asm/ps4.h"
text = ps4h.read_text()
if "struct pci_dev;" not in text.split("#ifdef CONFIG_X86_PS4", 1)[0]:
    text = text.replace(
        "#define _ASM_X86_PS4_H\n\n",
        "#define _ASM_X86_PS4_H\n\n"
        "/* Forward decl — asm headers must not pull linux/pci.h. */\n"
        "struct pci_dev;\n\n",
        1,
    )
    ps4h.write_text(text)

bridge = deps / "drivers/gpu/drm/amd/amdgpu/ps4_bridge.c"
text = bridge.read_text()
if '#include "ps4_bridge.h"' not in text:
    text = text.replace(
        '#include "ObjectID.h"\n',
        '#include "ObjectID.h"\n#include "ps4_bridge.h"\n',
        1,
    )
text = re.sub(
    r"^void ps4_bridge_mode_set\(",
    "static void ps4_bridge_mode_set(",
    text,
    count=1,
    flags=re.M,
)
bridge.write_text(text)

amdgpu = deps / "drivers/gpu/drm/amd/amdgpu"
for name, old in (
    (
        "atombios_crtc.c",
        "extern void ps4_bridge_probe_lane_status(const char *tag);",
    ),
    (
        "atombios_encoders.c",
        "extern void ps4_bridge_probe_lane_status(const char *tag);",
    ),
):
    path = amdgpu / name
    t = path.read_text()
    if '#include "ps4_bridge.h"' not in t and old in t:
        path.write_text(t.replace(old, '#include "ps4_bridge.h"', 1))

path = amdgpu / "amdgpu_encoders.c"
t = path.read_text()
pat = re.compile(
    r"#ifdef CONFIG_X86_PS4\nint\s*\nps4_bridge_register\(struct drm_connector \*connector,\n"
    r"\s*struct drm_encoder \*encoder\);\n\n",
    re.M,
)
if '#include "ps4_bridge.h"' not in t and pat.search(t):
    path.write_text(pat.sub('#ifdef CONFIG_X86_PS4\n#include "ps4_bridge.h"\n\n', t, count=1))

path = amdgpu / "amdgpu_connectors.c"
t = path.read_text()
pat = re.compile(
    r"#ifdef CONFIG_X86_PS4\n"
    r"int ps4_bridge_get_modes\(struct drm_connector \*connector\);\n"
    r"enum drm_mode_status ps4_bridge_mode_valid\(struct drm_connector \*connector,\n"
    r"\s*const struct drm_display_mode \*mode\);\n"
    r"enum drm_connector_status ps4_bridge_detect\(struct drm_connector \*connector,\n"
    r"\s*bool force\);\n\n\n",
    re.M,
)
if '#include "ps4_bridge.h"' not in t and pat.search(t):
    path.write_text(pat.sub('#ifdef CONFIG_X86_PS4\n#include "ps4_bridge.h"\n\n', t, count=1))

print("injected 0002o ps4_bridge prototype warning cleanup")
PY
	atv_kernel_ps4_bridge_prototypes_present || {
		echo "ERROR: 0002o ps4_bridge prototype cleanup failed"
		exit 1
	}
}

atv_kernel_ps4_0002n_driver_warnings_present() {
	grep -q 'ATV ps4 driver warning cleanup' "$DEPS/drivers/ps4/ps4-bpcie.c" 2>/dev/null
}

atv_kernel_inject_0002n_ps4_driver_warnings() {
	atv_kernel_ps4_0002n_driver_warnings_present && return 0
	python3 - "$DEPS" <<'PY'
import re
import sys
from pathlib import Path

deps = Path(sys.argv[1])
mark = "/* ATV ps4 driver warning cleanup */\n"

baikal = deps / "drivers/ps4/baikal.h"
text = baikal.read_text()
if mark not in text and "sc_devfn" in text:
    text = text.replace("\tunsigned int sc_devfn;\n", mark)
    baikal.write_text(text)

apcie = deps / "drivers/ps4/ps4-apcie.c"
text = apcie.read_text()
if mark not in text:
    text = text.replace(
        "\tstruct irq_cfg *cfg = irqd_cfg(data);\n",
        mark + "\t(void)irqd_cfg(data);\n",
        1,
    )
    text = text.replace("\tint i, base = 0;\n", "", 1)
    old = (
        "\tif ((ret = apcie_icc_init(sc)) < 0)\n"
        "\t\tgoto remove_glue;\n\n"
        "\tapcie_initialized = true;\n"
        "\treturn 0;\n\n"
        "remove_uart:\n"
        "\tapcie_uart_remove(sc);\n"
        "remove_glue:\n"
    )
    new = (
        "\tif ((ret = apcie_icc_init(sc)) < 0)\n"
        "\t\tgoto remove_glue;\n\n"
        "\tapcie_initialized = true;\n"
        "\treturn 0;\n\n"
        "remove_glue:\n"
    )
    if old in text:
        text = text.replace(old, new, 1)
    apcie.write_text(text)

icc_a = deps / "drivers/ps4/ps4-apcie-icc.c"
text = icc_a.read_text()
for fn, val in (("resetUsbPort", "0, on = 1"), ("resetBtWlan", "2, on = 3")):
    needle = f"\tu8 off = {val};\n"
    tag = f"ATV apcie-icc {fn}"
    if needle in text and tag not in text:
        text = text.replace(
            needle,
            f"/* {tag} */\n" + needle + "\t(void)off;\n\t(void)on;\n",
            1,
        )
icc_a.write_text(text)

bpcie = deps / "drivers/ps4/ps4-bpcie.c"
text = bpcie.read_text()
if "//this code equals msi_mask = 0;" in text:
    dead_unmask = re.compile(
        r"\treturn;\n\tstruct bpcie_dev \*sc = data->chip_data;\n.*?"
        r"//this code equals msi_mask = 0;\n\}",
        re.S,
    )
    text, n1 = dead_unmask.subn("\treturn;\n}", text, count=1)
    dead_mask = re.compile(
        r"\treturn;\n\tstruct bpcie_dev \*sc = data->chip_data;\n.*?"
        r"//this code equals msi_mask = 0xFFFFFFFF;\n\}",
        re.S,
    )
    text, n2 = dead_mask.subn("\treturn;\n}", text, count=1)
    if n1 != 1 or n2 != 1:
        raise SystemExit(f"0002n: bpcie dead-code strip failed unmask={n1} mask={n2}")

if "#if 0 /* ATV: unused bpcie_irq_msi_compose_msg */" not in text:
    text = text.replace(
        "static void bpcie_irq_msi_compose_msg(struct irq_data *data,\n",
        mark
        + "#if 0 /* ATV: unused bpcie_irq_msi_compose_msg */\n"
        "static void bpcie_irq_msi_compose_msg(struct irq_data *data,\n",
        1,
    )
    text = text.replace(
        "}\n\nstatic void bpcie_msi_unmask(struct irq_data *data)",
        "}\n#endif\n\nstatic void bpcie_msi_unmask(struct irq_data *data)",
        1,
    )
for sig in (
    "static u8 get_subfunc(unsigned long hwirq) {\n",
    "static u8 get_subfunc(unsigned int hwirq) {\n",
):
    if sig in text and "/* ATV: unused get_subfunc */" not in text:
        text = text.replace(sig, "/* ATV: unused get_subfunc */\n#if 0\n" + sig, 1)
        text = text.replace(
            "}\n\nstatic void bpcie_msi_write_msg",
            "}\n#endif\n\nstatic void bpcie_msi_write_msg",
            1,
        )
        break
if "/* ATV: unused bpcie_msi_calc_mask */" not in text:
    text = text.replace(
        "static void bpcie_msi_calc_mask(struct irq_data *data) {",
        "/* ATV: unused bpcie_msi_calc_mask */\n#if 0\nstatic void bpcie_msi_calc_mask(struct irq_data *data) {",
        1,
    )
    text = text.replace(
        "}\n\nstatic struct irq_chip bpcie_msi_controller",
        "}\n#endif\n\nstatic struct irq_chip bpcie_msi_controller",
        1,
    )
old = (
    "remove_uart:\n"
    "\tbpcie_uart_remove(sc);\n"
    "remove_glue:\n"
    "\tbpcie_glue_remove(sc);\n"
)
new = (
    "remove_uart:\n"
    "\tbpcie_uart_remove(sc);\n"
    "\tbpcie_glue_remove(sc);\n"
)
if old in text:
    text = text.replace(old, new, 1)
bpcie.write_text(text)

icc_b = deps / "drivers/ps4/ps4-bpcie-icc.c"
text = icc_b.read_text()
for fn, val in (("resetUsbPort", "0, on = 1"), ("resetBtWlan", "2, on = 3")):
    needle = f"\tu8 off = {val};\n"
    tag = f"ATV bpcie-icc {fn}"
    if needle in text and tag not in text:
        text = text.replace(
            needle,
            f"/* {tag} */\n" + needle + "\t(void)off;\n\t(void)on;\n",
            1,
        )
if "ATV bpcie-icc drop duplicate icc_reboot" not in text:
    text = re.sub(
        r"\nstatic void icc_reboot\(void\)\n\{\n"
        r"\tuint8_t command\[\] = \{\n"
        r"\t\t0, 1, 2, 0, 1, 0\n"
        r"\t\};\n"
        r"\tif \(bpcie_status\(\) != 1\)\n"
        r"\t\treturn;\n"
        r"\tbpcie_icc_cmd\(4, 1, command, sizeof\(command\), NULL, 0\);\n"
        r"\tmdelay\(3000\);\n"
        r"\tWARN_ON\(1\);\n"
        r"\}\n",
        "\n/* ATV bpcie-icc drop duplicate icc_reboot (ps4.c uses apcie icc_reboot) */\n",
        text,
        count=1,
    )
    icc_b.write_text(text)

print("injected 0002n ps4 driver warning cleanup")
PY
}

atv_kernel_ps4_b179_kexec_skip_decompress_validate_present() {
	grep -q 'ps4 kexec skip decompress validate' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_ps4_b180_kexec_head64_harden_present() {
	grep -q 'ps4 kexec head64 harden' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_ps4_b181_kexec_trampoline_teardown_present() {
	grep -q 'ps4 kexec skip trampoline teardown' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_ps4_b182_kexec_head64_entry_skip_present() {
	grep -q 'ps4 kexec head64 entry skip' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b181_kexec_trampoline_teardown() {
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec skip trampoline teardown */\n"
text = head.read_text()
start_fn = "asmlinkage __visible void __init __noreturn x86_64_start_kernel"
end_fn = "void __init __noreturn x86_64_start_reservations"
s = text.find(start_fn)
e = text.find(end_fn, s)
if s < 0 or e < 0:
	raise SystemExit("b181: x86_64_start_kernel span not found in head64.c")
chunk = text[s:e]
kexec_if = "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"


def bare(chunk: str, call: str) -> bool:
	stripped = call.lstrip()
	if call not in chunk:
		return False
	guarded = f"type_of_loader != 0xd0)\n\t\t{stripped}"
	return guarded not in chunk


changed = 0
# b187: only skip reset_early_page_tables — clear_page(init_top_pgt) must run (see b187).
for call in (
	"\treset_early_page_tables();\n",
):
	if bare(chunk, call):
		chunk = chunk.replace(call, mark + kexec_if + "\t\t" + call.lstrip(), 1)
		changed += 1
text = text[:s] + chunk + text[e:]
if changed:
	head.write_text(text)
	print("injected ps4 kexec skip trampoline teardown into head64.c")
elif mark in text:
	raise SystemExit(0)
else:
	raise SystemExit("b181: trampoline teardown anchors not found in head64.c")
PY
}

atv_kernel_inject_b182_kexec_head64_entry_skip() {
	atv_kernel_ps4_b182_kexec_head64_entry_skip_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec head64 entry skip */\n"
text = head.read_text()
start_fn = "asmlinkage __visible void __init __noreturn x86_64_start_kernel"
end_fn = "void __init __noreturn x86_64_start_reservations"
s = text.find(start_fn)
e = text.find(end_fn, s)
if s < 0 or e < 0:
	raise SystemExit("b182: x86_64_start_kernel span not found in head64.c")
chunk = text[s:e]
kexec_if = "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"


def bare(chunk: str, call: str) -> bool:
	stripped = call.lstrip()
	if call not in chunk:
		return False
	guarded = f"type_of_loader != 0xd0)\n\t\t{stripped}"
	return guarded not in chunk


changed = 0
for call in (
	"\t__native_tlb_flush_global(this_cpu_read(cpu_tlbstate.cr4));\n",
):
	if bare(chunk, call):
		chunk = chunk.replace(call, mark + kexec_if + "\t\t" + call.lstrip(), 1)
		changed += 1
text = text[:s] + chunk + text[e:]
if changed:
	head.write_text(text)
	print("injected ps4 kexec head64 entry skip into head64.c")
else:
	raise SystemExit("b182: head64 entry skip anchors not found")
PY
}

atv_kernel_ps4_b183_kexec_head64_unchain_present() {
	grep -q 'ps4 kexec head64 unchain required' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b183_kexec_head64_unchain_required() {
	atv_kernel_ps4_b183_kexec_head64_unchain_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import re
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec head64 unchain required */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
entry_mark = "/* ps4 kexec head64 entry skip */\n"
kexec_if = r"\tif \(\(\(struct boot_params \*\)real_mode_data\)->hdr\.type_of_loader != 0xd0\)\n"
required = (
	"copy_bootdata(__va(real_mode_data));",
	"idt_setup_early_handler();",
	"init_top_pgt[511] = early_top_pgt[511];",
)
changed = 0
for call in required:
	pat = entry_mark + kexec_if + r"\t\t" + re.escape(call) + r"\n"
	new, n = re.subn(pat, f"\t{call}\n", text)
	if n:
		text = new
		changed += n
if changed:
	text = text.replace(
		"asmlinkage __visible void __init __noreturn x86_64_start_kernel",
		mark + "asmlinkage __visible void __init __noreturn x86_64_start_kernel",
		1,
	)
	head.write_text(text)
	print("injected ps4 kexec head64 unchain required (b183)")
	raise SystemExit(0)
for call in required:
	guarded = kexec_if + r"\t\t" + re.escape(call)
	if guarded in text:
		raise SystemExit(
			"b183: still skipping required init — reset kernel tree (ATV_KERNEL_FAST=0) and re-apply"
		)
head.write_text(text.replace(
	"asmlinkage __visible void __init __noreturn x86_64_start_kernel",
	mark + "asmlinkage __visible void __init __noreturn x86_64_start_kernel",
	1,
) if mark not in text else text)
print("b183: required head64 init already bare on kexec path")
PY
}

atv_kernel_ps4_b183_kexec_skip_cr4_shadow_present() {
	grep -q 'ps4 kexec skip cr4_init_shadow' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b183_kexec_skip_cr4_shadow() {
	atv_kernel_ps4_b183_kexec_skip_cr4_shadow_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec skip cr4_init_shadow */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
call = "\tcr4_init_shadow();\n"
if call not in text:
	raise SystemExit("b183: cr4_init_shadow anchor not found")
kexec_if = "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"
text = text.replace(call, mark + kexec_if + "\t\tcr4_init_shadow();\n", 1)
head.write_text(text)
print("injected ps4 kexec skip cr4_init_shadow into head64.c")
PY
}

atv_kernel_ps4_b184_kexec_restore_clear_bss_present() {
	grep -q 'ps4 kexec restore clear_bss' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b184_kexec_restore_clear_bss() {
	atv_kernel_ps4_b184_kexec_restore_clear_bss_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import re
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec restore clear_bss */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
tramp = "/* ps4 kexec skip trampoline teardown */\n"
start_fn = "asmlinkage __visible void __init __noreturn x86_64_start_kernel"
end_fn = "void __init __noreturn x86_64_start_reservations"
s = text.find(start_fn)
e = text.find(end_fn, s)
if s < 0 or e < 0:
	raise SystemExit("b184: x86_64_start_kernel span not found")
chunk = text[s:e]
pat = (
	tramp
	+ r"\tif \(\(\(struct boot_params \*\)real_mode_data\)->hdr\.type_of_loader != 0xd0\)\n"
	+ r"\t\tclear_bss\(\);\n"
)
new_chunk, n = re.subn(pat, mark + "\tclear_bss();\n", chunk, count=1)
if n == 1:
	text = text[:s] + new_chunk + text[e:]
	head.write_text(text)
	print("injected ps4 kexec restore clear_bss (b184 unwrap)")
elif mark not in chunk and "\tclear_bss();\n" in chunk:
	guarded = "type_of_loader != 0xd0)\n\t\tclear_bss();"
	if guarded in chunk:
		raise SystemExit("b184: clear_bss still guarded — fix b181 list first")
	text = text[:s] + chunk.replace("\tclear_bss();\n", mark + "\tclear_bss();\n", 1) + text[e:]
	head.write_text(text)
	print("injected ps4 kexec restore clear_bss (b184 stamp)")
elif mark in text:
	raise SystemExit(0)
else:
	raise SystemExit("b184: clear_bss anchor missing in head64.c")
PY
}

atv_kernel_ps4_b187_kexec_restore_clear_page_present() {
	grep -q 'ps4 kexec restore clear_page' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b187_kexec_restore_clear_page() {
	atv_kernel_ps4_b187_kexec_restore_clear_page_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import re
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec restore clear_page */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
tramp = "/* ps4 kexec skip trampoline teardown */\n"
pat = (
	tramp
	+ r"\tif \(\(\(struct boot_params \*\)real_mode_data\)->hdr\.type_of_loader != 0xd0\)\n"
	+ r"\t\tclear_page\(init_top_pgt\);\n"
)
new, n = re.subn(pat, mark + "\tclear_page(init_top_pgt);\n", text, count=1)
if n == 1:
	head.write_text(new)
	print("injected ps4 kexec restore clear_page (b187 unwrap)")
	raise SystemExit(0)
if "\tclear_page(init_top_pgt);\n" in text:
	text = text.replace(
		"\tclear_page(init_top_pgt);\n",
		mark + "\tclear_page(init_top_pgt);\n",
		1,
	)
	head.write_text(text)
	print("injected ps4 kexec restore clear_page (b187 stamp)")
	raise SystemExit(0)
raise SystemExit("b187: clear_page(init_top_pgt) not found")
PY
}

atv_kernel_ps4_b192_early_scratch_present() {
	grep -q 'ps4 kexec b192 early scratch' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null \
		&& grep -q 'ps4 kexec b192 early scratch' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_ps4_b202_dense_scratch_present() {
	grep -q 'ps4 kexec b202 early scratch ATV5' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null \
		&& grep -q 'ps4 kexec b202 early scratch ATV6' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

# b192: write ATV2/ATV3 into ramoops PA so a soft reboot can dump hang locus.
atv_kernel_inject_b192_early_scratch_markers() {
	atv_kernel_ps4_b192_early_scratch_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$misc" && -f "$head" ]] || return 0
	python3 - "$misc" "$head" <<'PY'
import sys
from pathlib import Path

misc, head = Path(sys.argv[1]), Path(sys.argv[2])
mark_m = "\t/* ps4 kexec b192 early scratch ATV2 */\n"
text = misc.read_text()
if mark_m not in text:
	# Prefer after boot_params_ptr is live; fall back to function entry body.
	anchors = (
		"\t/* Save the pointer for asmlinkage helper functions. */\n"
		"\tboot_params_ptr = rmode;\n",
		"asmlinkage __visible void *extract_kernel(",
	)
	inj = (
		mark_m
		+ "\tif (boot_params_ptr && boot_params_ptr->hdr.type_of_loader == 0xd0)\n"
		+ "\t\t*(volatile unsigned int *)0x7efe8000UL = 0x41545632U;\n"
	)
	placed = False
	for a in anchors:
		if a in text:
			if a.startswith("asmlinkage"):
				# insert after opening brace of extract_kernel
				i = text.find(a)
				j = text.find("{", i)
				if j < 0:
					continue
				text = text[: j + 1] + "\n" + inj + text[j + 1 :]
			else:
				text = text.replace(a, a + inj, 1)
			placed = True
			break
	if not placed:
		raise SystemExit("b192: extract_kernel scratch anchor missing")
	misc.write_text(text)
	print("injected b192 early scratch ATV2 into misc.c")

mark_h = "\t/* ps4 kexec b192 early scratch ATV3 */\n"
text = head.read_text()
if mark_h not in text:
	needle = "asmlinkage __visible void __init __noreturn x86_64_start_kernel(char *real_mode_data)\n{\n"
	inj = (
		mark_h
		+ "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader == 0xd0)\n"
		+ "\t\t*(volatile unsigned int *)0x7efe8000UL = 0x41545633U;\n"
	)
	if needle not in text:
		needle = "asmlinkage __visible void __init __noreturn x86_64_start_kernel(char * real_mode_data)\n{\n"
	if needle not in text:
		raise SystemExit("b192: x86_64_start_kernel scratch anchor missing")
	head.write_text(text.replace(needle, needle + inj, 1))
	print("injected b192 early scratch ATV3 into head64.c")
PY
}

# b202: denser UART-ladder proxies — ATV5 after decompress_kernel, ATV6 before enter kernel.
atv_kernel_inject_b202_dense_scratch_markers() {
	atv_kernel_ps4_b202_dense_scratch_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import re, sys
from pathlib import Path

misc = Path(sys.argv[1])
text = misc.read_text()
changed = 0

mark5 = "\t/* ps4 kexec b202 early scratch ATV5 */\n"
if mark5 not in text:
	# 6.15 crashniels: decompress_kernel() wraps __decompress.
	m = re.search(
		r"(\tentry_offset = decompress_kernel\(output, virt_addr, error\);\s*\n)",
		text,
	)
	if not m:
		m = re.search(r"(\t__decompress\([^\n]*\n[^\n]*\);\s*\n)", text)
	if not m:
		m = re.search(r"(\t__decompress\([^\)]*\);\s*\n)", text)
	if not m:
		raise SystemExit("b202: decompress_kernel/__decompress call anchor missing")
	inj = (
		mark5
		+ "\tif (boot_params_ptr && boot_params_ptr->hdr.type_of_loader == 0xd0)\n"
		+ "\t\t*(volatile unsigned int *)0x7efe8000UL = 0x41545635U; /* ATV5 */\n"
	)
	text = text[: m.end()] + inj + text[m.end() :]
	changed += 1
	print("injected b202 early scratch ATV5 after decompress")

mark6 = "\t/* ps4 kexec b202 early scratch ATV6 */\n"
if mark6 not in text:
	m = re.search(r"(\treturn output \+ entry_offset;)", text)
	if not m:
		m = re.search(r"(\treturn \(void \*\)output;)", text)
	if not m:
		m = re.search(r"(\treturn output;)", text)
	if not m:
		raise SystemExit("b202: extract_kernel return output anchor missing")
	inj = (
		mark6
		+ "\tif (boot_params_ptr && boot_params_ptr->hdr.type_of_loader == 0xd0)\n"
		+ "\t\t*(volatile unsigned int *)0x7efe8000UL = 0x41545636U; /* ATV6 */\n"
	)
	text = text[: m.start()] + inj + text[m.start() :]
	changed += 1
	print("injected b202 early scratch ATV6 before return entry")

if changed:
	misc.write_text(text)
else:
	print("b202 dense scratch already present")
PY
}

# D2 / b220: remove b205/b206/b208/b219 isolate gates so decompress runs stock
# (still under ATV_MINIMAL_KEXEC_INJECT — no b166–b191 tower).
atv_kernel_strip_stock_decompress_isolates() {
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
text = misc.read_text()
orig = text

for mark in (
	"/* ps4 kexec b219 skip parse_mem_encrypt */\n",
	"/* ps4 kexec b208 skip get_rsdp_addr */\n",
	"/* ps4 kexec b206 skip sanitize_boot_params */\n",
	"/* ps4 kexec b205 VGA-zero only (keep console_init) */\n",
):
	text = text.replace(mark, "")

unwrap = [
	(
		"\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tparse_mem_encrypt(&boot_params_ptr->hdr);\n",
		"\tparse_mem_encrypt(&boot_params_ptr->hdr);\n",
	),
	(
		"\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n",
		"\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n",
	),
	(
		"\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tsanitize_boot_params(boot_params_ptr);\n",
		"\tsanitize_boot_params(boot_params_ptr);\n",
	),
]
for a, b in unwrap:
	text = text.replace(a, b)

vid_stock = (
	"\tif (boot_params_ptr->screen_info.orig_video_mode == 7) {\n"
	"\t\tvidmem = (char *) 0xb0000;\n"
	"\t\tvidport = 0x3b4;\n"
	"\t} else {\n"
	"\t\tvidmem = (char *) 0xb8000;\n"
	"\t\tvidport = 0x3d4;\n"
	"\t}\n"
	"\n"
	"\tlines = boot_params_ptr->screen_info.orig_video_lines;\n"
	"\tcols = boot_params_ptr->screen_info.orig_video_cols;\n"
)
vid_gated = (
	"\tif (boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
	"\t\tlines = cols = 0;\n"
	"\t} else {\n"
	+ vid_stock
	+ "\t}\n"
)
if vid_gated in text:
	text = text.replace(vid_gated, vid_stock, 1)

if text != orig:
	misc.write_text(text)
	print("stripped b205/b206/b208/b219 stock-decompress isolates from misc.c")
else:
	print("stock-decompress isolates already absent in misc.c")
PY
}

# b219: on stock decompress, skip parse_mem_encrypt alone (b175 bundled it with
# console_init restore + a loader e820 wipe; never clean A/B on b201+ minimal).
atv_kernel_ps4_b219_kexec_nomemenc_present() {
	grep -q 'ps4 kexec b219 skip parse_mem_encrypt' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b219_kexec_nomemenc() {
	atv_kernel_ps4_b219_kexec_nomemenc_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec b219 skip parse_mem_encrypt */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
needle = "\tparse_mem_encrypt(&boot_params_ptr->hdr);\n"
idx = text.find(needle)
if idx < 0:
	raise SystemExit("b219: parse_mem_encrypt call not found in misc.c")
window = text[max(0, idx - 160) : idx]
if "type_of_loader != 0xd0" in window:
	# Already gated (b175 tower); stamp b219 mark.
	text = text.replace(needle, mark + needle, 1)
else:
	text = text.replace(
		needle,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tparse_mem_encrypt(&boot_params_ptr->hdr);\n",
		1,
	)
misc.write_text(text)
print("injected b219 skip parse_mem_encrypt into misc.c")
PY
}

# b208: on stock decompress, skip get_rsdp_addr only (acpi=off was Orbis cmdline;
# RSDP poke in decompress was never isolated on the b201+ stock path).
# Do NOT skip handle_relocations alone — needs fixed load addr (unsafe A/B).
atv_kernel_ps4_b208_kexec_norsdp_present() {
	grep -q 'ps4 kexec b208 skip get_rsdp_addr' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b208_kexec_norsdp() {
	atv_kernel_ps4_b208_kexec_norsdp_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec b208 skip get_rsdp_addr */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
needle = "\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n"
idx = text.find(needle)
if idx < 0:
	raise SystemExit("b208: get_rsdp_addr assignment not found in misc.c")
window = text[max(0, idx - 160) : idx]
if "type_of_loader != 0xd0" in window or "kexec decompress min" in window:
	text = text.replace(needle, mark + needle, 1)
else:
	text = text.replace(
		needle,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n",
		1,
	)
misc.write_text(text)
print("injected b208 skip get_rsdp_addr into misc.c")
PY
}

# b206: on stock decompress, skip sanitize_boot_params only (not full b170).
atv_kernel_ps4_b206_kexec_nosanitize_present() {
	grep -q 'ps4 kexec b206 skip sanitize_boot_params' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b206_kexec_nosanitize() {
	atv_kernel_ps4_b206_kexec_nosanitize_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec b206 skip sanitize_boot_params */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
needle = "\tsanitize_boot_params(boot_params_ptr);\n"
idx = text.find(needle)
if idx < 0:
	raise SystemExit("b206: sanitize_boot_params call not found in misc.c")
window = text[max(0, idx - 160) : idx]
if "type_of_loader != 0xd0" in window:
	# Already gated (b170); just stamp b206 mark.
	text = text.replace(needle, mark + needle, 1)
else:
	text = text.replace(
		needle,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tsanitize_boot_params(boot_params_ptr);\n",
		1,
	)
misc.write_text(text)
print("injected b206 skip sanitize_boot_params into misc.c")
PY
}

# b205: on stock decompress (minimal tower), VGA-port zero ONLY.
# Keep console_init (HDMI/tty0 goal). Do NOT re-apply full b170 or b171 —
# those were Console-No; this isolates VGA MMIO alone on the b201+ stock path.
atv_kernel_ps4_b205_kexec_novga_console_present() {
	grep -q 'ps4 kexec b205 VGA-zero only' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b205_kexec_novga_console() {
	atv_kernel_ps4_b205_kexec_novga_console_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec b205 VGA-zero only (keep console_init) */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)

vid = (
	"\tif (boot_params_ptr->screen_info.orig_video_mode == 7) {\n"
	"\t\tvidmem = (char *) 0xb0000;\n"
	"\t\tvidport = 0x3b4;\n"
	"\t} else {\n"
	"\t\tvidmem = (char *) 0xb8000;\n"
	"\t\tvidport = 0x3d4;\n"
	"\t}\n"
	"\n"
	"\tlines = boot_params_ptr->screen_info.orig_video_lines;\n"
	"\tcols = boot_params_ptr->screen_info.orig_video_cols;\n"
)
if "kexec decompress min" in text:
	# Already VGA-gated via b170; just stamp b205 mark next to it.
	text = text.replace(
		"/* ps4 kexec decompress min */\n",
		mark + "/* ps4 kexec decompress min */\n",
		1,
	)
	misc.write_text(text)
	print("marked b205 on existing b170 VGA gate (keep console_init)")
	raise SystemExit(0)
if vid not in text:
	raise SystemExit("b205: VGA vidmem anchors not found in misc.c")
text = text.replace(
	vid,
	mark
	+ "\tif (boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
	"\t\tlines = cols = 0;\n"
	"\t} else {\n"
	+ vid
	+ "\t}\n",
	1,
)
misc.write_text(text)
print("injected b205 VGA-zero only (console_init kept) into misc.c")
PY
}

# b204: dual-write every ATV scratch stamp (NVS + soft-RAM mirror) — UART proxy without wires.
atv_kernel_ps4_b204_scratch_mirror_present() {
	grep -q 'ps4 kexec b204 scratch mirror' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null \
		&& grep -q '0x7f000000UL' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null \
		&& grep -q '0x7f000000UL' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b204_scratch_mirror() {
	atv_kernel_ps4_b204_scratch_mirror_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$misc" && -f "$head" ]] || return 0
	python3 - "$misc" "$head" <<'PY'
import re, sys
from pathlib import Path

def dualize(text: str) -> str:
	"""Stamp writes to 0x7efe8000 get NVS meta + soft-RAM mirror.
	Brace-less `if (cond)\\n\\tstamp;` becomes a braced block (no -Wmisleading-indentation).
	"""
	out = []
	lines = text.splitlines(keepends=True)
	i = 0
	while i < len(lines):
		line = lines[i]
		m = re.search(r"\*\(volatile unsigned int \*\)0x7efe8000UL = (0x4154563[0-6]U)", line)
		already = i + 1 < len(lines) and "0x7f000000UL" in lines[i + 1]
		if m and "b204" not in line and not already:
			ind = re.match(r"(\s*)", line).group(1)
			val = m.group(1)
			mirror = [
				f"{ind}*(volatile unsigned int *)0x7f000000UL = {val}; /* ps4 kexec b204 scratch mirror */\n",
				f"{ind}*(volatile unsigned int *)0x7efe8010UL = 0x41545653U;\n",
				f"{ind}*(volatile unsigned int *)0x7efe8014UL = {val};\n",
			]
			prev = out[-1] if out else ""
			if re.match(r"\s*if \(.*\)\s*$", prev.rstrip("\n")) and "{" not in prev:
				if_ind = re.match(r"(\s*)", prev).group(1)
				out[-1] = prev.rstrip("\n") + " {\n"
				out.append(line)
				out.extend(mirror)
				out.append(f"{if_ind}}}\n")
			else:
				out.append(line)
				out.extend(mirror)
			i += 1
			continue
		out.append(line)
		i += 1
	return "".join(out)

for path in map(Path, sys.argv[1:]):
	text = path.read_text()
	new = dualize(text)
	if new != text:
		path.write_text(new)
		print(f"b204 scratch mirror applied: {path}")
	else:
		print(f"b204 scratch mirror already present or no stamps: {path}")
PY
}

atv_kernel_ps4_b187_kexec_skip_early_printk_present() {
	grep -q 'ps4 kexec skip early_printk' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b187_kexec_skip_early_printk() {
	atv_kernel_ps4_b187_kexec_skip_early_printk_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec skip early_printk */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
needle = '\tearly_printk("ATV early boot: x86_64_start_kernel\\n");\n'
if needle not in text:
	raise SystemExit("b187: early_printk marker not found in head64.c")
wrap = (
	mark
	+ "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"
	+ '\t\tearly_printk("ATV early boot: x86_64_start_kernel\\n");\n'
)
head.write_text(text.replace(needle, wrap, 1))
print("injected ps4 kexec skip early_printk (b187)")
PY
}

atv_kernel_ps4_b185_kexec_restore_cr4_tlb_present() {
	grep -q 'ps4 kexec restore cr4 tlb' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b185_kexec_restore_cr4_tlb() {
	atv_kernel_ps4_b185_kexec_restore_cr4_tlb_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import re
import sys
from pathlib import Path

head = Path(sys.argv[1])
stamp = "/* ps4 kexec restore cr4 tlb */\n"
text = head.read_text()
if stamp in text:
	raise SystemExit(0)
kexec_if = (
	r"\s*if \(\(\(struct boot_params \*\)real_mode_data\)->hdr\.type_of_loader != 0xd0\)\s*\n"
)
changed = 0
for block_mark, call in (
	("/* ps4 kexec skip cr4_init_shadow */\n", "cr4_init_shadow();"),
	(
		"/* ps4 kexec head64 entry skip */\n",
		"__native_tlb_flush_global(this_cpu_read(cpu_tlbstate.cr4));",
	),
):
	pat = re.escape(block_mark) + kexec_if + r"\s+" + re.escape(call) + r"\s*\n"
	new, n = re.subn(pat, stamp + f"\t{call}\n", text, count=1)
	if n:
		text = new
		changed += n
if not changed and "ps4 kexec skip cr4_init_shadow" not in text:
	if stamp not in text:
		text = text.replace(
			"asmlinkage __visible void __init __noreturn x86_64_start_kernel",
			stamp + "asmlinkage __visible void __init __noreturn x86_64_start_kernel",
			1,
		)
	changed = 1
elif not changed:
	raise SystemExit("b185: guarded cr4/tlb present but unwrap failed")
if stamp not in text:
	text = text.replace(
		"asmlinkage __visible void __init __noreturn x86_64_start_kernel",
		stamp + "asmlinkage __visible void __init __noreturn x86_64_start_kernel",
		1,
	)
head.write_text(text)
print("injected ps4 kexec restore cr4+tlb (b185)")
PY
}

atv_kernel_ps4_b185_kexec_skip_platform_quirks_present() {
	grep -q 'ps4 kexec skip platform quirks' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b185_kexec_skip_platform_quirks() {
	atv_kernel_ps4_b185_kexec_skip_platform_quirks_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec skip platform quirks */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
call = "\tx86_early_init_platform_quirks();\n"
if call not in text:
	raise SystemExit("b185: x86_early_init_platform_quirks anchor missing")
wrap = (
	mark
	+ "\tif (boot_params.hdr.type_of_loader != 0xd0)\n"
	+ "\t\tx86_early_init_platform_quirks();\n"
)
text = text.replace(call, wrap, 1)
head.write_text(text)
print("injected ps4 kexec skip platform quirks (b185)")
PY
}

atv_kernel_ps4_b186_kexec_skip_decompress_console_present() {
	grep -q 'ps4 kexec b186 skip decompress console' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b186_kexec_skip_decompress_console() {
	atv_kernel_ps4_b186_kexec_skip_decompress_console_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec b186 skip decompress console */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
old = (
	"/* ps4 kexec restore decompress console */\n"
	"\tinit_default_io_ops();\n"
	"\tconsole_init();\n\n"
)
new = (
	mark
	+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0) {\n"
	"\t\tinit_default_io_ops();\n"
	"\t\tconsole_init();\n"
	"\t}\n\n"
)
if old not in text:
	raise SystemExit("b186: b181 restore decompress console block not found")
misc.write_text(text.replace(old, new, 1))
print("injected ps4 kexec b186 skip decompress console")
PY
}

atv_kernel_ps4_b186_restore_platform_quirks_present() {
	grep -q 'ps4 kexec restore platform quirks' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b186_restore_platform_quirks() {
	# Historical: b186 unwrapped b185's skip. b191 keeps quirks skipped on kexec.
	atv_kernel_inject_b191_keep_platform_quirks_skipped
}

atv_kernel_ps4_b191_keep_platform_quirks_skipped_present() {
	grep -q 'ps4 kexec skip platform quirks' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null \
		&& ! grep -q 'ps4 kexec restore platform quirks' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

# b191: leave x86_early_init_platform_quirks skipped on type_of_loader==0xd0.
# b185 shipped that skip; b186 restored quirks and was console-tested (still no bootstrap).
# Skipping quirks alone was never console-tested — Orbis MSRs may trip Linux quirks.
atv_kernel_inject_b191_keep_platform_quirks_skipped() {
	atv_kernel_ps4_b191_keep_platform_quirks_skipped_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import re
import sys
from pathlib import Path

head = Path(sys.argv[1])
text = head.read_text()
skip_mark = "/* ps4 kexec skip platform quirks */\n"
restore_mark = "/* ps4 kexec restore platform quirks */\n"
wrap = (
	skip_mark
	+ "\tif (boot_params.hdr.type_of_loader != 0xd0)\n"
	+ "\t\tx86_early_init_platform_quirks();\n"
)
# Undo b186 restore if present in a reused tree.
pat = (
	re.escape(restore_mark)
	+ r"\tx86_early_init_platform_quirks\(\);\n"
)
new, n = re.subn(pat, wrap, text, count=1)
if n == 1:
	head.write_text(new)
	print("injected b191: re-skip platform quirks (undo b186 restore)")
	raise SystemExit(0)
if skip_mark in text and "type_of_loader != 0xd0" in text[
	text.find(skip_mark) : text.find(skip_mark) + 160
]:
	# Already skipped; strip any leftover restore stamp.
	if restore_mark in text:
		head.write_text(text.replace(restore_mark, "", 1))
		print("injected b191: dropped restore stamp; quirks stay skipped")
	raise SystemExit(0)
# Fresh tree: apply b185-style skip.
call = "\tx86_early_init_platform_quirks();\n"
if call not in text:
	raise SystemExit("b191: x86_early_init_platform_quirks anchor missing")
head.write_text(text.replace(call, wrap, 1))
print("injected b191: skip platform quirks on kexec")
PY
}

atv_kernel_ps4_b186_kexec_guard_head64_printk_present() {
	grep -q 'ps4 kexec guard head64 printk' "$DEPS/arch/x86/kernel/head64.c" 2>/dev/null
}

atv_kernel_inject_b186_kexec_guard_head64_printk() {
	atv_kernel_ps4_b186_kexec_guard_head64_printk_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec guard head64 printk */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
kexec_if = "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"
changed = 0
enter = '\n\tprintk(KERN_ALERT "ATV early boot: x86_64_start_kernel enter\\n");\n'
if enter in text:
	text = text.replace(
		enter,
		"\n"
		+ mark
		+ kexec_if
		+ '\t\tprintk(KERN_ALERT "ATV early boot: x86_64_start_kernel enter\\n");\n',
		1,
	)
	changed += 1
res_marker = (
	'\tprintk(KERN_ALERT "ATV early boot: before start_kernel subarch=%u\\n",\n'
	"\t       boot_params.hdr.hardware_subarch);\n"
)
if res_marker in text:
	text = text.replace(
		res_marker,
		mark
		+ "\tif (boot_params.hdr.type_of_loader != 0xd0)\n"
		+ "\t\tprintk(KERN_ALERT \"ATV early boot: before start_kernel subarch=%u\\n\",\n"
		+ "\t\t       boot_params.hdr.hardware_subarch);\n",
		1,
	)
	changed += 1
if changed:
	head.write_text(text)
	print("injected ps4 kexec guard head64 printk (b186)")
elif "ATV early boot: x86_64_start_kernel enter" in text:
	head.write_text(
		text.replace(
			"asmlinkage __visible void __init __noreturn x86_64_start_kernel",
			mark + "asmlinkage __visible void __init __noreturn x86_64_start_kernel",
			1,
		)
	)
	raise SystemExit(0)
else:
	raise SystemExit("b186: head64 printk anchors missing")
PY
}

atv_kernel_ps4_b181_restore_decompress_console_present() {
	grep -q 'ps4 kexec restore decompress console' "$DEPS/arch/x86/boot/compressed/misc.c" 2>/dev/null
}

atv_kernel_inject_b181_restore_decompress_console() {
	atv_kernel_ps4_b181_restore_decompress_console_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import re
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec restore decompress console */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
skip = re.compile(
	r"/\* ps4 kexec skip console_init \*/\n"
	r"\tif \(boot_params_ptr->hdr.type_of_loader != 0xd0\)\n"
	r"\t\t(init_default_io_ops|console_init)\(\);\n",
)
new, n = skip.subn("", text)
if n < 1:
	raise SystemExit("b181: no kexec console_init skip blocks in misc.c")
anchor = (
	"/* ps4 kexec decompress harden */\n"
	"\tif (boot_params_ptr->hdr.type_of_loader != 0xd0) {\n"
	"\t\tearly_tdx_detect();\n"
	"\t\tearly_sev_detect();\n"
	"\t}\n\n\n"
)
insert = anchor + mark + "\tinit_default_io_ops();\n\tconsole_init();\n\n"
if anchor not in new:
	raise SystemExit("b181: early_tdx anchor not found in misc.c")
if "\tinit_default_io_ops();\n" not in new:
	new = new.replace(anchor, insert, 1)
else:
	new = new.replace(anchor, anchor + mark, 1)
misc.write_text(new)
print("injected ps4 kexec restore decompress console into misc.c")
PY
}

atv_kernel_inject_b180_kexec_head64_harden() {
	atv_kernel_ps4_b180_kexec_head64_harden_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec head64 harden */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
kexec_if = "\tif (((struct boot_params *)real_mode_data)->hdr.type_of_loader != 0xd0)\n"
changed = 0
for call in ("\tsme_early_init();\n", "\tkasan_early_init();\n"):
	if call in text:
		text = text.replace(
			call,
			mark + kexec_if + "\t\t" + call.lstrip(),
			1,
		)
		changed += 1
smap = "\tsme_map_bootdata(real_mode_data);\n"
if smap in text:
	text = text.replace(
		smap,
		mark + kexec_if + "\t\tsme_map_bootdata(real_mode_data);\n",
		1,
	)
	changed += 1
unmap = "\tsme_unmap_bootdata(real_mode_data);\n"
if unmap in text:
	text = text.replace(
		unmap,
		mark + kexec_if + "\t\tsme_unmap_bootdata(real_mode_data);\n",
		1,
	)
	changed += 1
san = "\tsanitize_boot_params(&boot_params);\n"
if san in text:
	text = text.replace(
		san,
		mark + "\tif (boot_params.hdr.type_of_loader != 0xd0)\n" + "\t\tsanitize_boot_params(&boot_params);\n",
		1,
	)
	changed += 1
if changed:
	head.write_text(text)
	print("injected ps4 kexec head64 harden into head64.c")
else:
	raise SystemExit("b180: no head64 harden anchors")
PY
}

atv_kernel_inject_b179_kexec_skip_decompress_validate() {
	atv_kernel_ps4_b179_kexec_skip_decompress_validate_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec skip decompress validate */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
anchor = "\t/* Validate memory location choices. */\n"
if anchor not in text:
	raise SystemExit("b179: validate anchor not found in misc.c")
validation = (
	anchor
	+ "\tif ((unsigned long)output & (MIN_KERNEL_ALIGN - 1))\n"
	+ '\t\terror("Destination physical address inappropriately aligned");\n'
	+ "\tif (virt_addr & (MIN_KERNEL_ALIGN - 1))\n"
	+ '\t\terror("Destination virtual address inappropriately aligned");\n'
)
idx = text.find(validation)
if idx < 0:
	raise SystemExit("b179: validation block prefix not found in misc.c")
# Find end: last #endif before "Decompressing Linux"
start = idx
end_marker = '\tdebug_putstr("\\nDecompressing Linux... ");\n'
end = text.find(end_marker, start)
if end < 0:
	raise SystemExit("b179: Decompressing Linux anchor not found")
block = text[start:end]
if "CONFIG_RELOCATABLE" not in block:
	raise SystemExit("b179: unexpected validation block shape")
indented = "".join("\t" + line if line.strip() else line for line in block.splitlines(keepends=True))
wrapped = (
	mark
	+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0) {\n"
	+ indented
	+ "\t} else {\n"
	+ '\t\tdebug_putstr("ATV kexec skip decompress validate\\n");\n'
	+ "\t}\n\n"
)
misc.write_text(text[:start] + wrapped + text[end:])
print("injected ps4 kexec skip decompress validate into misc.c")
PY
}

atv_kernel_inject_b178_kexec_skip_load_ucode() {
	atv_kernel_ps4_b178_kexec_skip_load_ucode_present && return 0
	local head="$DEPS/arch/x86/kernel/head64.c"
	[[ -f "$head" ]] || return 0
	python3 - "$head" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "/* ps4 kexec skip load_ucode_bsp */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
needles = (
	"\tload_ucode_bsp();\n",
	"\n\tload_ucode_bsp();\n",
)
for needle in needles:
	if needle in text:
		repl = (
			mark
			+ "\tif (boot_params.hdr.type_of_loader != 0xd0)\n"
			+ "\t\tload_ucode_bsp();\n"
		)
		head.write_text(text.replace(needle, repl, 1))
		print("injected ps4 kexec skip load_ucode_bsp into head64.c")
		raise SystemExit(0)
raise SystemExit("b178: load_ucode_bsp not found in head64.c")
PY
}

atv_kernel_inject_b177_kexec_skip_verify_cpu() {
	atv_kernel_ps4_b177_kexec_skip_verify_cpu_present && return 0
	local head_asm="$DEPS/arch/x86/boot/compressed/head_64.S"
	[[ -f "$head_asm" ]] || return 0
	python3 - "$head_asm" <<'PY'
import sys
from pathlib import Path

head = Path(sys.argv[1])
mark = "\t/* ps4 kexec skip verify_cpu */\n"
text = head.read_text()
if mark in text:
	raise SystemExit(0)
needle = (
	"\t/* Make sure cpu supports long mode. */\n"
	"\tcall\tverify_cpu\n"
)
skip = (
	mark
	+ "\tcmpb\t$0xd0, 0x201(%esi)\t/* hdr.type_of_loader (kexec=0xd0) */\n"
	+ "\tje\t.Lps4_kexec_skip_verify_cpu\n"
)
tail = (
	"\t.Lps4_kexec_skip_verify_cpu:\n"
)
if needle not in text:
	raise SystemExit("b177: verify_cpu block not found in head_64.S")
text = text.replace(needle, skip + needle, 1)
if ".Lps4_kexec_skip_verify_cpu:" not in text:
	text = text.replace(
		"\tjnz\t.Lno_longmode\n",
		"\tjnz\t.Lno_longmode\n" + tail,
		1,
	)
head.write_text(text)
print("injected ps4 kexec skip verify_cpu into head_64.S")
PY
}

atv_kernel_inject_b175_kexec_decompress_fixup() {
	atv_kernel_ps4_b175_kexec_decompress_fixup_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec decompress debug */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
changed = 0

# b173: skipping console_init left debug_putstr without a backend — restore console_init
# when b170 already zeroed VGA fields for type_of_loader==0xd0.
old_ci = (
	mark
	+ "/* ps4 kexec skip console_init */\n"
	+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
	+ "\t\tconsole_init();\n"
)
if old_ci in text:
	text = text.replace(old_ci, mark + "\tconsole_init();\n", 1)
	changed += 1

enc = "\tparse_mem_encrypt(&boot_params_ptr->hdr);\n"
if enc in text and "type_of_loader != 0xd0" not in text[text.find(enc) - 120 : text.find(enc)]:
	text = text.replace(
		enc,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tparse_mem_encrypt(&boot_params_ptr->hdr);\n",
		1,
	)
	changed += 1

if changed:
	misc.write_text(text)
	print("injected ps4 kexec decompress fixup (b175) into misc.c")
else:
	raise SystemExit("b175: no decompress fixup anchors in misc.c")
PY
}

atv_kernel_inject_b171_kexec_skip_console_init() {
	atv_kernel_ps4_b181_restore_decompress_console_present && return 0
	atv_kernel_ps4_b171_kexec_skip_console_init_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec skip console_init */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
changed = 0
for needle, wrap in (
	("\tinit_default_io_ops();\n", "init_default_io_ops"),
	("\tconsole_init();\n", "console_init"),
):
	if needle not in text:
		continue
	text = text.replace(
		needle,
		mark
		+ f"\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		f"\t\t{wrap}();\n",
		1,
	)
	changed += 1
if changed:
	misc.write_text(text)
	print("injected ps4 kexec skip console_init into misc.c")
else:
	raise SystemExit("b171: console_init anchors not found in misc.c")
PY
}

atv_kernel_inject_b170_kexec_decompress_min() {
	atv_kernel_ps4_b170_kexec_decompress_min_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import re
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec decompress min */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
changed = 0

# No VGA/MMIO in decompress on PS4 kexec (Orbis leaves garbage screen_info).
vid = (
	"\tif (boot_params_ptr->screen_info.orig_video_mode == 7) {\n"
	"\t\tvidmem = (char *) 0xb0000;\n"
	"\t\tvidport = 0x3b4;\n"
	"\t} else {\n"
	"\t\tvidmem = (char *) 0xb8000;\n"
	"\t\tvidport = 0x3d4;\n"
	"\t}\n"
	"\n"
	"\tlines = boot_params_ptr->screen_info.orig_video_lines;\n"
	"\tcols = boot_params_ptr->screen_info.orig_video_cols;\n"
)
if vid in text and "kexec decompress min" not in text:
	text = text.replace(
		vid,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
		"\t\tlines = cols = 0;\n"
		"\t} else {\n"
		+ vid
		+ "\t}\n",
		1,
	)
	changed += 1

san = "\tsanitize_boot_params(boot_params_ptr);\n"
if san in text:
	text = text.replace(
		san,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader != 0xd0)\n"
		"\t\tsanitize_boot_params(boot_params_ptr);\n",
		1,
	)
	changed += 1

rsdp = "\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n"
if rsdp in text:
	text = text.replace(
		rsdp,
		mark
		+ "\tif (boot_params_ptr->hdr.type_of_loader == 0xd0)\n"
		"\t\tboot_params_ptr->acpi_rsdp_addr = 0;\n"
		"\telse\n"
		"\t\tboot_params_ptr->acpi_rsdp_addr = get_rsdp_addr();\n",
		1,
	)
	changed += 1

# handle_relocations() — kexec gather already placed the image at 0x06000000.
hre = re.search(
	r"static void handle_relocations\(void \*output, unsigned long output_len,\s*\n"
	r"\t\t\t\t\t unsigned long virt_addr\)\s*\n"
	r"\{\n",
	text,
)
if hre and "kexec skip handle_relocations" not in text:
	insert = (
		mark
		+ "\tif (boot_params_ptr && boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
		'\t\tdebug_putstr("ATV kexec skip handle_relocations\\n");\n'
		"\t\treturn;\n"
		"\t}\n\n"
	)
	text = text[: hre.end()] + insert + text[hre.end() :]
	changed += 1

if changed:
	misc.write_text(text)
	print("injected ps4 kexec decompress min into misc.c")
else:
	raise SystemExit("b170: no anchors in misc.c")
PY
}

atv_kernel_inject_b169_kexec_no_kaslr_reloc() {
	atv_kernel_ps4_b169_kexec_no_kaslr_reloc_present && return 0
	local misc="$DEPS/arch/x86/boot/compressed/misc.c"
	[[ -f "$misc" ]] || return 0
	python3 - "$misc" <<'PY'
import sys
from pathlib import Path

misc = Path(sys.argv[1])
mark = "/* ps4 kexec skip choose_random_location */\n"
text = misc.read_text()
if mark in text:
	raise SystemExit(0)
import re
pat = re.compile(
	r"\tchoose_random_location\(\(unsigned long\)input_data, input_len,\s*\n"
	r"[\t ]+\(unsigned long \*\)&output,\s*\n"
	r"[\t ]+needed_size,\s*\n"
	r"[\t ]+&virt_addr\);\n",
	re.M,
)
m = pat.search(text)
if not m:
	raise SystemExit("b169: choose_random_location call not found in misc.c")
needle = m.group(0)
replacement = (
	mark
	+ "\tif (boot_params_ptr->hdr.type_of_loader == 0xd0) {\n"
	"\t\tvirt_addr = LOAD_PHYSICAL_ADDR;\n"
	'\t\tdebug_putstr("ATV kexec skip choose_random_location\\n");\n'
	"\t} else {\n"
	+ needle
	+ "\t}\n"
)
text = text.replace(needle, replacement, 1)
misc.write_text(text)
print("injected ps4 kexec skip choose_random_location into misc.c")
PY
}

atv_kernel_inject_b163_kexec_arena() {
	atv_kernel_inject_ps4_kexec_memblock_reserve
	atv_kernel_inject_ps4_init_mem_arena_end
	atv_kernel_inject_head64_early_printk
	atv_kernel_inject_compressed_subarch_diag
	# Essentials for PS4 kexec bring-up + log markers (always).
	atv_kernel_inject_b165_kexec_decompress
	atv_kernel_inject_b167_kexec_kaslr_off
	atv_kernel_inject_b192_early_scratch_markers
	atv_kernel_inject_b202_dense_scratch_markers
	atv_kernel_inject_b204_scratch_mirror
	# b201: after full quiesce matrix No — drop experimental skip tower so decompress/
	# head64 follow stock paths (console + early_printk kept for HDMI/tty0 goal).
	if [[ "${ATV_MINIMAL_KEXEC_INJECT:-}" == 1 ]]; then
		echo "ATV_MINIMAL_KEXEC_INJECT=1 — skipping b166–b191 experimental kexec skips"
		# D2 / b220: true stock decompress — no VGA/sanitize/rsdp/mem_encrypt skips.
		if [[ "${ATV_TRUE_STOCK_DECOMPRESS:-}" == 1 ]]; then
			echo "ATV_TRUE_STOCK_DECOMPRESS=1 — strip b205/b206/b208/b219 isolate skips (D2 baseline)"
			atv_kernel_strip_stock_decompress_isolates
		else
			# b205 VGA-zero, b206 sanitize, b208 get_rsdp, b219 mem_encrypt — each isolated on stock.
			atv_kernel_inject_b205_kexec_novga_console
			atv_kernel_inject_b206_kexec_nosanitize
			atv_kernel_inject_b208_kexec_norsdp
			atv_kernel_inject_b219_kexec_nomemenc
		fi
		# H1 / b221: clean A/B — skip x86_early_init_platform_quirks alone on stock head64.
		if [[ "${ATV_H1_SKIP_PLATFORM_QUIRKS:-}" == 1 ]]; then
			echo "ATV_H1_SKIP_PLATFORM_QUIRKS=1 — skip platform quirks on kexec (H1)"
			atv_kernel_inject_b191_keep_platform_quirks_skipped
		fi
		return 0
	fi
	atv_kernel_inject_b166_kexec_decompress_harden
	atv_kernel_inject_b169_kexec_no_kaslr_reloc
	atv_kernel_inject_b170_kexec_decompress_min
	atv_kernel_inject_b171_kexec_skip_console_init
	atv_kernel_inject_b175_kexec_decompress_fixup
	atv_kernel_inject_b177_kexec_skip_verify_cpu
	atv_kernel_inject_b178_kexec_skip_load_ucode
	atv_kernel_inject_b179_kexec_skip_decompress_validate
	atv_kernel_inject_b180_kexec_head64_harden
	atv_kernel_inject_b181_kexec_trampoline_teardown
	atv_kernel_inject_b181_restore_decompress_console
	atv_kernel_inject_b183_kexec_head64_unchain_required
	atv_kernel_inject_b184_kexec_restore_clear_bss
	atv_kernel_inject_b185_kexec_restore_cr4_tlb
	atv_kernel_inject_b185_kexec_skip_platform_quirks
	atv_kernel_inject_b186_kexec_skip_decompress_console
	# b191: do NOT restore quirks (b186 undid b185; that combo was never a clean A/B on console).
	atv_kernel_inject_b191_keep_platform_quirks_skipped
	atv_kernel_inject_b186_kexec_guard_head64_printk
	atv_kernel_inject_b187_kexec_restore_clear_page
	atv_kernel_inject_b187_kexec_skip_early_printk
}

atv_kernel_inject_b162_early_boot_path() {
	atv_kernel_inject_head64_start_kernel_markers
	atv_kernel_inject_compressed_boot_markers
	atv_kernel_inject_ps4_safe_mem_mapping
}

atv_kernel_inject_ps4_post_initrd_hooks() {
	atv_kernel_inject_ps4_mtrr_skip
	atv_kernel_inject_initramfs_diag
	atv_kernel_inject_setup_arch_done
	atv_kernel_inject_b162_early_boot_path
	atv_kernel_inject_0002n_ps4_driver_warnings
	atv_kernel_inject_ps4_bridge_prototypes
	atv_kernel_inject_b163_kexec_arena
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
	atv_kernel_ps4_0002n_driver_warnings_present || missing+=("0002n ps4 driver warning cleanup")
	atv_kernel_ps4_bridge_prototypes_present || missing+=("0002o ps4_bridge prototype warnings")
	atv_kernel_ps4_initrd_fixup_present || missing+=("PS4 initrd direct-map (setup.c)")
	atv_kernel_ps4_mtrr_skip_present || missing+=("PS4 mtrr_trim skip (setup.c)")
	atv_kernel_initramfs_diag_present || missing+=("initramfs unpack diag")
	atv_kernel_head64_boot_marker_present || missing+=("head64 start_reservations marker")
	atv_kernel_b162_early_path_present || missing+=("b162 early boot path (head64 + init_mem_mapping)")
	atv_kernel_ps4_kexec_memblock_reserve_present || missing+=("b163 ps4 kexec memblock reserve")
	atv_kernel_ps4_init_mem_arena_present || missing+=("b163 ps4 init_mem_mapping arena end")
	atv_kernel_ps4_b165_init_mem_present || missing+=("b165 ps4 init_mem no-shrink")
	atv_kernel_ps4_kexec_subarch_relax_present || missing+=("b165 kexec subarch relax")
	atv_kernel_ps4_b167_kexec_kaslr_present || missing+=("b167 kexec kaslr off")
	atv_kernel_ps4_b192_early_scratch_present || missing+=("b192 early scratch ATV2/ATV3 markers")
	atv_kernel_ps4_b202_dense_scratch_present || missing+=("b202 dense scratch ATV5/ATV6 markers")
	atv_kernel_ps4_b204_scratch_mirror_present || missing+=("b204 scratch NVS+RAM mirror")
	if [[ "${ATV_MINIMAL_KEXEC_INJECT:-}" == 1 ]]; then
		if [[ "${ATV_TRUE_STOCK_DECOMPRESS:-}" == 1 ]]; then
			# D2: isolates must be absent.
			atv_kernel_ps4_b205_kexec_novga_console_present && missing+=("b205 still present (want true stock)")
			atv_kernel_ps4_b206_kexec_nosanitize_present && missing+=("b206 still present (want true stock)")
			atv_kernel_ps4_b208_kexec_norsdp_present && missing+=("b208 still present (want true stock)")
			atv_kernel_ps4_b219_kexec_nomemenc_present && missing+=("b219 still present (want true stock)")
		else
			atv_kernel_ps4_b205_kexec_novga_console_present || missing+=("b205 VGA-zero on stock decompress")
			atv_kernel_ps4_b206_kexec_nosanitize_present || missing+=("b206 skip sanitize_boot_params")
			atv_kernel_ps4_b208_kexec_norsdp_present || missing+=("b208 skip get_rsdp_addr")
			atv_kernel_ps4_b219_kexec_nomemenc_present || missing+=("b219 skip parse_mem_encrypt")
		fi
		if [[ "${ATV_H1_SKIP_PLATFORM_QUIRKS:-}" == 1 ]]; then
			atv_kernel_ps4_b191_keep_platform_quirks_skipped_present \
				|| missing+=("H1: platform quirks skip missing")
		fi
	fi
	# Full experimental tower required unless minimal (b201+) after quiesce matrix close.
	if [[ "${ATV_MINIMAL_KEXEC_INJECT:-}" != 1 ]]; then
		atv_kernel_ps4_b166_decompress_harden_present || missing+=("b166 kexec decompress harden")
		atv_kernel_ps4_b169_kexec_no_kaslr_reloc_present || missing+=("b169 kexec no choose_random_location")
		atv_kernel_ps4_b170_kexec_decompress_min_present || missing+=("b170 kexec decompress min")
		if ! atv_kernel_ps4_b181_restore_decompress_console_present \
			&& ! atv_kernel_ps4_b171_kexec_skip_console_init_present; then
			missing+=("b171/b181 kexec decompress console")
		fi
		atv_kernel_ps4_b175_kexec_decompress_fixup_present || missing+=("b175 kexec decompress fixup")
		atv_kernel_ps4_b177_kexec_skip_verify_cpu_present || missing+=("b177 kexec skip verify_cpu")
		atv_kernel_ps4_b178_kexec_skip_load_ucode_present || missing+=("b178 kexec skip load_ucode_bsp")
		atv_kernel_ps4_b179_kexec_skip_decompress_validate_present || missing+=("b179 kexec skip decompress validate")
		atv_kernel_ps4_b180_kexec_head64_harden_present || missing+=("b180 kexec head64 harden")
		atv_kernel_ps4_b181_kexec_trampoline_teardown_present || missing+=("b181 kexec skip trampoline teardown")
		atv_kernel_ps4_b181_restore_decompress_console_present || missing+=("b181 kexec restore decompress console")
		atv_kernel_ps4_b183_kexec_head64_unchain_present || missing+=("b183 kexec head64 unchain required")
		atv_kernel_ps4_b185_kexec_restore_cr4_tlb_present \
			|| atv_kernel_ps4_b183_kexec_skip_cr4_shadow_present \
			|| missing+=("b183/b185 kexec cr4+tlb path")
		atv_kernel_ps4_b184_kexec_restore_clear_bss_present || missing+=("b184 kexec restore clear_bss")
		atv_kernel_ps4_b185_kexec_restore_cr4_tlb_present || missing+=("b185 kexec restore cr4+tlb")
		atv_kernel_ps4_b191_keep_platform_quirks_skipped_present \
			|| atv_kernel_ps4_b185_kexec_skip_platform_quirks_present \
			|| missing+=("b185/b191 platform quirks skipped on kexec")
		atv_kernel_ps4_b186_kexec_skip_decompress_console_present \
			|| atv_kernel_ps4_b181_restore_decompress_console_present \
			|| missing+=("b181/b186 decompress console path")
		atv_kernel_ps4_b186_kexec_guard_head64_printk_present || missing+=("b186 kexec guard head64 printk")
		atv_kernel_ps4_b187_kexec_restore_clear_page_present || missing+=("b187 kexec restore clear_page")
		atv_kernel_ps4_b187_kexec_skip_early_printk_present || missing+=("b187 kexec skip early_printk")
	else
		echo "ATV_MINIMAL_KEXEC_INJECT=1 — assert essentials only (experimental tower not required)"
	fi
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