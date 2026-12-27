#!/usr/bin/env bash
# Unit tests for atv_lib (fast by default). Coverage: ATV_COVERAGE=1
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REL="${ROOT}/releases/release-1.0"
cd "$REL"
export PYTHONPATH="$REL${PYTHONPATH:+:$PYTHONPATH}"

# Avoid tools/bin/git recursive wrapper (hangs pytest on kernel_patch_fingerprint).
sanitize_path_for_unit_tests() {
  local entry out='' sep=''
  IFS=':' read -r -a parts <<<"${PATH:-}"
  for entry in "${parts[@]}"; do
    [[ -n "$entry" ]] || continue
    case "$entry" in
      */tools/bin) continue ;;
    esac
    out+="${sep}${entry}"
    sep=':'
  done
  PATH="${out:-/usr/bin:/bin:/usr/sbin:/sbin}"
}
sanitize_path_for_unit_tests

ATV_UNIT_TEST_TIMEOUT="${ATV_UNIT_TEST_TIMEOUT:-45}"

run_pytest_with_timeout() {
  if command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$ATV_UNIT_TEST_TIMEOUT" "$@"
  elif command -v timeout >/dev/null 2>&1; then
    timeout "$ATV_UNIT_TEST_TIMEOUT" "$@"
  else
    python3 - "$ATV_UNIT_TEST_TIMEOUT" "$@" <<'PY'
import subprocess, sys
secs = int(sys.argv[1])
cmd = sys.argv[2:]
try:
    raise SystemExit(subprocess.call(cmd, timeout=secs))
except subprocess.TimeoutExpired:
    print(f"ERROR: unit tests exceeded {secs}s (likely hang; check git on PATH)", file=sys.stderr)
    raise SystemExit(124)
PY
  fi
}

if ! python3 -c 'import pytest' 2>/dev/null; then
  python3 -m pip install --user pytest
fi
if ! python3 -c 'import pytest_timeout' 2>/dev/null; then
  python3 -m pip install --user pytest-timeout
fi

UNIT="${ROOT}/tests/unit"
PYTEST_BASE=(python3 -m pytest -p no:cacheprovider)

if [[ "${ATV_RUN_LEGACY_TESTS:-}" == 1 ]]; then
  run_pytest_with_timeout "${PYTEST_BASE[@]}" "${ROOT}/releases/release-1.0/tests" "$@"
  exit $?
fi

if [[ "${ATV_COVERAGE:-0}" != 1 ]]; then
  run_pytest_with_timeout "${PYTEST_BASE[@]}" "$UNIT" -q "$@"
  exit $?
fi

if ! python3 -c 'import coverage' 2>/dev/null; then
  python3 -m pip install --user coverage
fi

COVERAGE_FILE="${TMPDIR:-/tmp}/atv-lib-$UID.coverage"
export COVERAGE_FILE
rm -f "$COVERAGE_FILE" "${COVERAGE_FILE}.*" 2>/dev/null || true

# Run from release-1.0 so coverage only sees atv_lib (not build/ symlinks at repo root).
run_pytest_with_timeout python3 -m coverage run --rcfile="${ROOT}/.coveragerc" -m pytest -p no:cacheprovider "$UNIT" -q "$@"
python3 -m coverage report --rcfile="${ROOT}/.coveragerc"