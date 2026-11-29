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

atv_kernel_inject_b171_kexec_skip_console_init() {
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
	atv_kernel_inject_b165_kexec_decompress
	atv_kernel_inject_b166_kexec_decompress_harden
	atv_kernel_inject_b167_kexec_kaslr_off
	atv_kernel_inject_b169_kexec_no_kaslr_reloc
	atv_kernel_inject_b170_kexec_decompress_min
	atv_kernel_inject_b171_kexec_skip_console_init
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
	atv_kernel_ps4_initrd_fixup_present || missing+=("PS4 initrd direct-map (setup.c)")
	atv_kernel_ps4_mtrr_skip_present || missing+=("PS4 mtrr_trim skip (setup.c)")
	atv_kernel_initramfs_diag_present || missing+=("initramfs unpack diag")
	atv_kernel_head64_boot_marker_present || missing+=("head64 start_reservations marker")
	atv_kernel_b162_early_path_present || missing+=("b162 early boot path (head64 + init_mem_mapping)")
	atv_kernel_ps4_kexec_memblock_reserve_present || missing+=("b163 ps4 kexec memblock reserve")
	atv_kernel_ps4_init_mem_arena_present || missing+=("b163 ps4 init_mem_mapping arena end")
	atv_kernel_ps4_b165_init_mem_present || missing+=("b165 ps4 init_mem no-shrink")
	atv_kernel_ps4_kexec_subarch_relax_present || missing+=("b165 kexec subarch relax")
	atv_kernel_ps4_b166_decompress_harden_present || missing+=("b166 kexec decompress harden")
	atv_kernel_ps4_b167_kexec_kaslr_present || missing+=("b167 kexec kaslr off")
	atv_kernel_ps4_b169_kexec_no_kaslr_reloc_present || missing+=("b169 kexec no choose_random_location")
	atv_kernel_ps4_b170_kexec_decompress_min_present || missing+=("b170 kexec decompress min")
	atv_kernel_ps4_b171_kexec_skip_console_init_present || missing+=("b171 kexec skip console_init")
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