# shellcheck shell=bash
# Sourced by android-tv-build-live.sh — progress polling while docker builds run.
# Poll output goes to stderr; build log still tees to the file and stdout.
ATV_LIVE_POLL_SEC="${ATV_LIVE_POLL_SEC:-5}"
ATV_LIVE_POLL_PID=""
ATV_LIVE_POLL_FLAG=""

_atv_live_ensure_path() {
	local root="${1:?}"
	# shellcheck source=lib/repo-path.sh
	source "$root/scripts/lib/repo-path.sh" 2>/dev/null || true
}

_atv_live_log_tail_hint() {
	local log="$1"
	[[ -f "$log" ]] || return 0
	if grep -q 'PATCH FAILED\|Error 2\|No such file or directory: .cc.\|SystemExit' "$log" 2>/dev/null; then
		grep -E 'PATCH FAILED|Error 2|SystemExit|raise ' "$log" 2>/dev/null | tail -1
		return 0
	fi
	# Prefer recent high-signal lines
	local line
	line=$(grep -E '^(Applying |Built:|  CC |  LD |BUILD |Kernel:|Preparing PKG|ATV_STAGE:)' "$log" 2>/dev/null | tail -1)
	[[ -n "$line" ]] && printf '%s' "$line" && return 0
	tail -1 "$log" 2>/dev/null | head -c 120
}

_atv_live_kernel_metrics() {
	local log="$1" art="$2"
	local cc=0
	[[ -f "$log" ]] && cc=$(grep -cE '^  CC ' "$log" 2>/dev/null || true)
	local artb=""
	[[ -f "$art" ]] && artb="$(wc -c <"$art" | tr -d ' ')B"
	printf 'CC~%s' "${cc:-0}"
	[[ -n "$artb" ]] && printf ' %s' "$artb"
}

_atv_live_release_metrics() {
	local log="$1" pkg="$2"
	local line=""
	[[ -f "$log" ]] && line=$(grep -E 'Preparing PKG|build-release|launcher_elf|PkgTool' "$log" 2>/dev/null | tail -1)
	local pkgb=""
	[[ -f "$pkg" ]] && pkgb="$(wc -c <"$pkg" | tr -d ' ')B"
	[[ -n "$line" ]] && printf '%s' "$(echo "$line" | head -c 80)"
	[[ -n "$pkgb" ]] && printf ' pkg~%s' "$pkgb"
}

atv_live_poll_start() {
	local stage="$1" log="$2" kind="${3:-generic}" extra="${4:-}"
	[[ -n "$ATV_LIVE_POLL_PID" ]] && atv_live_poll_stop
	ATV_LIVE_POLL_FLAG="$(mktemp)"
	touch "$log"
	(
		local n=0
		while [[ -f "$ATV_LIVE_POLL_FLAG" ]]; do
			n=$((n + 1))
			local lines=0 hint metrics=""
			[[ -f "$log" ]] && lines=$(wc -l <"$log" | tr -d ' ')
			hint="$(_atv_live_log_tail_hint "$log")"
			case "$kind" in
			kernel) metrics="$(_atv_live_kernel_metrics "$log" "$extra")" ;;
			release) metrics="$(_atv_live_release_metrics "$log" "$extra")" ;;
			esac
			local dock=""
			if command -v docker >/dev/null 2>&1; then
				local cnt
				cnt=$(docker ps -q 2>/dev/null | wc -l | tr -d ' ')
				[[ "${cnt:-0}" -gt 0 ]] && dock=" docker×${cnt}"
			fi
			printf '\033[2K\r[%s] #%d %s lines%s | %s | %s\n' \
				"$stage" "$n" "$lines" "$dock" "${metrics:-…}" "${hint:-waiting…}" >&2
			sleep "$ATV_LIVE_POLL_SEC"
		done
	) &
	ATV_LIVE_POLL_PID=$!
}

atv_live_poll_stop() {
	[[ -z "$ATV_LIVE_POLL_FLAG" ]] && return 0
	rm -f "$ATV_LIVE_POLL_FLAG"
	[[ -n "$ATV_LIVE_POLL_PID" ]] && wait "$ATV_LIVE_POLL_PID" 2>/dev/null || true
	ATV_LIVE_POLL_PID=""
	ATV_LIVE_POLL_FLAG=""
	printf '\033[2K\r' >&2
}

atv_live_banner() {
	local title="$1"
	printf '\n══════════════════════════════════════════════════════════\n' >&2
	printf '  %s\n' "$title" >&2
	printf '  log: %s\n' "$2" >&2
	printf '══════════════════════════════════════════════════════════\n\n' >&2
}

atv_live_done() {
	local ok="$1" msg="$2"
	if [[ "$ok" == ok ]]; then
		printf '\n✓ %s\n' "$msg" >&2
	else
		printf '\n✗ %s\n' "$msg" >&2
	fi
}