# shellcheck shell=bash
# Record / query Baikal kernel build wall times (docs/KERNEL-BUILD-TIMING.json).

atv_kernel_timing_json() {
	local root="${1:?}"
	printf '%s' "$root/docs/KERNEL-BUILD-TIMING.json"
}

# Print recommended AwaitShell block_until_ms for kernel builds.
# Usage: atv_kernel_timing_wait_hint "$ROOT" [fast0|fast1]
atv_kernel_timing_wait_hint() {
	local root="${1:?}"
	local mode="${2:-fast0}"
	local json
	json="$(atv_kernel_timing_json "$root")"
	python3 - "$json" "$mode" <<'PY'
import json, sys
from pathlib import Path
path, mode = Path(sys.argv[1]), sys.argv[2]
key = "cold_fast0" if mode in ("fast0", "0", "cold") else "incremental_fast1"
d = json.loads(path.read_text()) if path.is_file() else {}
pred = (d.get("predict") or {}).get(key) or {}
ms = int(pred.get("await_block_until_ms") or (1350000 if key == "cold_fast0" else 600000))
human = pred.get("await_human") or f"~{ms/60000:.1f} min"
pattern = pred.get("poll_pattern") or r"CRC32 0x|✓ Kernel:|Done\. Tail logs|ERROR:|Error 1|exit_code:"
baseline = pred.get("baseline_ms")
print(f"mode={key}")
print(f"block_until_ms={ms}")
print(f"await_human={human}")
print(f"poll_pattern={pattern}")
if baseline is not None:
    print(f"baseline_ms={baseline}")
    print(f"baseline_human={int(baseline)//60000}m {(baseline/1000)%60:.3f}s")
PY
}

# Append one successful (or failed) sample after a kernel stage.
# Usage: atv_kernel_timing_record "$ROOT" id elapsed_ms ok|fail [note] [crc32] [bytes]
atv_kernel_timing_record() {
	local root="${1:?}"
	local sid="${2:?}"
	local elapsed_ms="${3:?}"
	local result="${4:-ok}"
	local note="${5:-}"
	local crc="${6:-}"
	local bytes="${7:-}"
	local fast="${ATV_KERNEL_FAST:-1}"
	local json
	json="$(atv_kernel_timing_json "$root")"
	python3 - "$json" "$sid" "$elapsed_ms" "$result" "$note" "$crc" "$bytes" "$fast" <<'PY'
import json, sys
from datetime import datetime, timezone
from pathlib import Path

path = Path(sys.argv[1])
sid, elapsed_ms, result, note, crc, nbytes, fast = sys.argv[2:9]
elapsed_ms = int(float(elapsed_ms))
elapsed_s = elapsed_ms / 1000.0
m, s = divmod(elapsed_s, 60)
sample = {
    "id": sid,
    "date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
    "atv_kernel_fast": int(fast) if str(fast).isdigit() else fast,
    "note": note or "",
    "ended_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
    "elapsed_ms": elapsed_ms,
    "elapsed_s": round(elapsed_s, 3),
    "elapsed_human": f"{int(m)}m {s:.3f}s",
    "result": result,
}
if crc:
    sample["bzImage_crc32"] = crc
if nbytes:
    sample["bzImage_bytes"] = int(nbytes)

d = json.loads(path.read_text()) if path.is_file() else {"samples": [], "predict": {}}
d.setdefault("samples", [])
d["samples"] = [x for x in d["samples"] if x.get("id") != sid] + [sample]
d["updated"] = sample["date"]

# Refresh cold baseline from latest successful FAST=0 sample
ok_fast0 = [
    x for x in d["samples"]
    if x.get("result") == "ok" and str(x.get("atv_kernel_fast")) in ("0", "False", "false")
]
if ok_fast0:
    latest = ok_fast0[-1]
    base = int(latest["elapsed_ms"])
    d.setdefault("predict", {})
    d["predict"]["cold_fast0"] = {
        "description": "ATV_KERNEL_FAST=0 full rebuild (reset tree, recompile)",
        "baseline_ms": base,
        "await_block_until_ms": int(base * 1.25),
        "await_human": f"~{base * 1.25 / 60000:.1f} min (baseline × 1.25)",
        "poll_pattern": r"CRC32 0x|✓ Kernel:|Done\. Tail logs|ERROR:|Error 1|exit_code:",
        "from_sample": latest.get("id"),
    }
ok_fast1 = [
    x for x in d["samples"]
    if x.get("result") == "ok" and str(x.get("atv_kernel_fast")) in ("1", "True", "true")
]
d.setdefault("predict", {})
if ok_fast1:
    latest = ok_fast1[-1]
    base = int(latest["elapsed_ms"])
    d["predict"]["incremental_fast1"] = {
        "description": "ATV_KERNEL_FAST=1 incremental (default; patch stamp hit)",
        "baseline_ms": base,
        "await_block_until_ms": int(base * 1.5),
        "await_human": f"~{base * 1.5 / 60000:.1f} min (baseline × 1.5)",
        "poll_pattern": r"CRC32 0x|✓ Kernel:|Done\. Tail logs|ERROR:|Error 1|exit_code:",
        "from_sample": latest.get("id"),
    }
else:
    d["predict"].setdefault(
        "incremental_fast1",
        {
            "description": "ATV_KERNEL_FAST=1 incremental (default; patch stamp hit)",
            "baseline_ms": None,
            "await_block_until_ms": 600000,
            "await_human": "~10 min until measured; use cold if unsure",
            "poll_pattern": r"CRC32 0x|✓ Kernel:|Done\. Tail logs|ERROR:|Error 1|exit_code:",
        },
    )

path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(d, indent=2) + "\n")
print(f"Recorded kernel timing {sample['elapsed_human']} → {path}")
PY
}
