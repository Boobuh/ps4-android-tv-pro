#!/usr/bin/env bash
# Baikal quiesce matrix — single place to pick the next cell without duplicating work.
#
#   bash scripts/android-tv-baikal-quiesce-cell.sh status
#   bash scripts/android-tv-baikal-quiesce-cell.sh next          # print next untested
#   bash scripts/android-tv-baikal-quiesce-cell.sh 6             # set cell (refuses if result=no)
#   bash scripts/android-tv-baikal-quiesce-cell.sh 6 force       # override refuse
#   bash scripts/android-tv-baikal-quiesce-cell.sh 6 ship        # set + release + FTP
#   bash scripts/android-tv-baikal-quiesce-cell.sh mark 4 no     # after FTP pull
#
# Source of truth: docs/BAIKAL-QUIESCE-MATRIX.json + docs/BAIKAL-BOOT-EXPERIMENT-LOG.md
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || true

MASK_H="$ROOT/releases/release-1.0/loader-source/linux/ps4-kexec-common/baikal-quiesce.h"
BUILD_H="$ROOT/releases/release-1.0/source/build-id.h"
MATRIX_JSON="$ROOT/docs/BAIKAL-QUIESCE-MATRIX.json"

cell_name() {
	case "$1" in
	0) echo "none" ;;
	1) echo "iommu" ;;
	2) echo "msi" ;;
	3) echo "iommu-msi" ;;
	4) echo "gpu" ;;
	5) echo "iommu-gpu" ;;
	6) echo "msi-gpu" ;;
	7) echo "iommu-msi-gpu" ;;
	*) echo "bad" ;;
	esac
}

cell_bits() {
	local c=$1
	printf "IOMMU=%s MSI=%s GPU=%s" \
		"$(((c & 1) != 0))" "$(((c & 2) != 0))" "$(((c & 4) != 0))"
}

read_active_cell() {
	python3 - <<'PY' "$MASK_H"
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"#define ATV_BAIKAL_QUIESCE_MASK\s+([^\n]+)", text)
if not m:
    print(0)
    raise SystemExit(0)
expr = m.group(1).strip()
env = {"ATV_BQ_IOMMU": 1, "ATV_BQ_MSI": 2, "ATV_BQ_GPU": 4, "IOMMU": 1, "MSI": 2, "GPU": 4}
try:
    val = eval(expr, {"__builtins__": {}}, env)
except Exception:
    val = 0
print(int(val) & 7)
PY
}

matrix_get() {
	python3 - <<'PY' "$MATRIX_JSON" "$@"
import json, sys
man = json.loads(open(sys.argv[1]).read())
cmd = sys.argv[2]
if cmd == "dump":
    print(json.dumps(man, indent=2))
elif cmd == "result":
    print(man["cells"][sys.argv[3]]["result"])
elif cmd == "next":
    for c in man.get("next_untested") or []:
        if man["cells"][str(c)]["result"] == "untested":
            print(c)
            raise SystemExit(0)
    for c in range(8):
        if man["cells"][str(c)]["result"] == "untested":
            print(c)
            raise SystemExit(0)
    print("")
elif cmd == "prior":
    cell = man["cells"][sys.argv[3]]
    b = cell.get("build") or "—"
    print(f"{b} {cell['result']}")
PY
}

matrix_mark() {
	local cell="$1" result="$2" build="${3:-}" note="${4:-}"
	python3 - <<'PY' "$MATRIX_JSON" "$cell" "$result" "$build" "$note"
import json, sys
path, cell, result, build, note = sys.argv[1:6]
man = json.loads(open(path).read())
c = man["cells"][cell]
c["result"] = result
if build:
    c["build"] = build
if note:
    c["note"] = note
man["next_untested"] = [i for i in range(8) if man["cells"][str(i)]["result"] == "untested"]
if result == "shipped":
    man["active_cell"] = int(cell)
open(path, "w").write(json.dumps(man, indent=2) + "\n")
print(f"matrix cell {cell} → {result}")
print("remaining untested:", man["next_untested"])
PY
}

show_status() {
	local cur
	cur=$(read_active_cell)
	echo "Active cell (from baikal-quiesce.h): $cur ($(cell_name "$cur")) — $(cell_bits "$cur")"
	grep -E 'ATV_BUILD_ID' "$BUILD_H" || true
	echo ""
	echo "Matrix (HPET always off) — do not re-test result=no:"
	printf "  %-4s %-14s %-28s %-16s %s\n" "cell" "name" "bits" "result" "build/note"
	local c
	for c in 0 1 2 3 4 5 6 7; do
		printf "  %-4s %-14s %-28s %-16s %s\n" \
			"$c" "$(cell_name "$c")" "$(cell_bits "$c")" \
			"$(matrix_get prior "$c")" "$(matrix_get result "$c" >/dev/null; python3 -c "import json;print(json.load(open('$MATRIX_JSON'))['cells']['$c'].get('note',''))" 2>/dev/null | cut -c1-48)"
	done
	echo ""
	local nxt
	nxt=$(matrix_get next)
	if [[ -n "$nxt" ]]; then
		echo "Next untested cell: $nxt ($(cell_name "$nxt")) — $(cell_bits "$nxt")"
		echo "  bash scripts/android-tv-baikal-quiesce-cell.sh $nxt ship"
	else
		echo "All 8 quiesce cells tested — close loader matrix; move to early kernel/UART."
	fi
	echo "After FTP pull: bash scripts/android-tv-baikal-quiesce-cell.sh mark <cell> no|yes"
	echo "Log: docs/BAIKAL-BOOT-EXPERIMENT-LOG.md"
}

set_cell() {
	local cell="$1"
	local force="${2:-}"
	[[ "$cell" =~ ^[0-7]$ ]] || { echo "cell must be 0..7" >&2; exit 2; }

	local prev
	prev=$(matrix_get result "$cell")
	if [[ "$prev" == "no" && "$force" != "force" && "$force" != "ship" ]]; then
		echo "REFUSE: cell $cell already result=no (see docs/BAIKAL-QUIESCE-MATRIX.json)." >&2
		echo "  Re-run only with new evidence: $0 $cell force" >&2
		exit 3
	fi
	if [[ "$prev" == "no" && "$force" == "ship" ]]; then
		echo "REFUSE: cell $cell already ruled out — not shipping a duplicate." >&2
		echo "  Override only: $0 $cell force && $0 $cell ship" >&2
		exit 3
	fi

	local name build_id expr
	name=$(cell_name "$cell")
	# Keep monotonic build nick from current ATV_BUILD_ID major.minor if present
	build_id="1.1-qcell${cell}-${name}"
	case "$cell" in
	0) expr="0u" ;;
	1) expr="ATV_BQ_IOMMU" ;;
	2) expr="ATV_BQ_MSI" ;;
	3) expr="(ATV_BQ_IOMMU | ATV_BQ_MSI)" ;;
	4) expr="ATV_BQ_GPU" ;;
	5) expr="(ATV_BQ_IOMMU | ATV_BQ_GPU)" ;;
	6) expr="(ATV_BQ_MSI | ATV_BQ_GPU)" ;;
	7) expr="(ATV_BQ_IOMMU | ATV_BQ_MSI | ATV_BQ_GPU)" ;;
	esac

	python3 - "$MASK_H" "$expr" <<'PY'
import re, sys
path, expr = sys.argv[1], sys.argv[2]
text = open(path).read()
new, n = re.subn(
    r"(#define ATV_BAIKAL_QUIESCE_MASK\s+)[^\n]+",
    r"\g<1>" + expr,
    text,
    count=1,
)
if n != 1:
    raise SystemExit(f"failed to patch mask define (n={n})")
open(path, "w").write(new)
print("mask →", expr)
PY

	python3 - "$BUILD_H" "$build_id" <<'PY'
import re, sys
path, bid = sys.argv[1], sys.argv[2]
text = open(path).read()
new, n = re.subn(
    r'(#define ATV_BUILD_ID\s+")[^"]+(")',
    r"\g<1>" + bid + r"\g<2>",
    text,
    count=1,
)
if n != 1:
    raise SystemExit("failed to patch ATV_BUILD_ID")
open(path, "w").write(new)
print("build-id →", bid)
PY

	matrix_mark "$cell" "shipped" "qcell${cell}" "set via android-tv-baikal-quiesce-cell.sh"
	# restore active_build_id
	python3 - <<'PY' "$MATRIX_JSON" "$build_id" "$cell"
import json, sys
path, bid, cell = sys.argv[1:4]
man = json.loads(open(path).read())
man["active_build_id"] = bid
man["active_cell"] = int(cell)
open(path, "w").write(json.dumps(man, indent=2) + "\n")
PY

	echo "Set cell $cell ($name) — $(cell_bits "$cell")"
	echo "Update docs/BAIKAL-BOOT-EXPERIMENT-LOG.md after console FTP pull."
}

CMD="${1:-status}"
case "$CMD" in
status) show_status ;;
next)
	n=$(matrix_get next)
	if [[ -z "$n" ]]; then
		echo "none — matrix complete" >&2
		exit 1
	fi
	echo "$n $(cell_name "$n") $(cell_bits "$n")"
	;;
mark)
	[[ $# -ge 3 ]] || { echo "Usage: $0 mark <0-7> <no|yes|shipped|untested> [build] [note]" >&2; exit 2; }
	matrix_mark "$2" "$3" "${4:-}" "${5:-}"
	;;
[0-7])
	set_cell "$CMD" "${2:-}"
	if [[ "${2:-}" == "ship" || "${3:-}" == "ship" ]]; then
		bash "$ROOT/scripts/android-tv-build-live.sh" release upload
		echo ""
		echo "Uploaded. GoldHEN Package Installer → install → open Android TV once."
		echo "After boot + Orbis reboot: bash scripts/android-tv-console-check-all-logs.sh"
		echo "Then: bash scripts/android-tv-baikal-quiesce-cell.sh mark $CMD no|yes"
	fi
	;;
*)
	echo "Usage: $0 status | next | mark <cell> <result> | <0-7> [force|ship]" >&2
	exit 2
	;;
esac
