#!/usr/bin/env bash
# Run Android TV Baikal builds with live stdout + polled progress on stderr.
#
# Usage:
#   bash scripts/android-tv-build-live.sh              # kernel → assets → PKG
#   bash scripts/android-tv-build-live.sh kernel         # bzImage-baikal only (fast after 1st run)
#   bash scripts/android-tv-build-live.sh release        # PKG only (incremental + kexec cache)
#   bash scripts/android-tv-build-live.sh payload        # boot-payload after kernel-only
#   bash scripts/android-tv-build-live.sh upload         # FTP after PKG
# Fast paths: docs/BUILD-SPEED.md
#   ATV_LIVE_POLL_SEC=3 bash scripts/android-tv-build-live.sh
#
# Logs: tmp/android-tv-kernel-build.log, tmp/android-tv-release-build.log
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/docker-env.sh
source "$ROOT/scripts/lib/docker-env.sh"
# shellcheck source=lib/atv-build-live.sh
source "$ROOT/scripts/lib/atv-build-live.sh"
_atv_live_ensure_path "$ROOT"

ASSETS="$ROOT/build/android-tv-assets"
# Proven boot limits and the known-good kernel: one file, read by the guards
# below, scripts/atv-diff-vs-known-good.sh and the unit tests.
source "$ROOT/scripts/atv-boot-limits.env"
# android-pro (6.15) ships the crashniels build; android-pro-54 (K1) ships neocine-mts-android.
if [[ "${ATV_BOOT_PROFILE:-android-pro}" == android-pro-54 ]]; then
	KERNEL_ART="${ATV_KERNEL_ART:-$ROOT/$ATV_KNOWN_GOOD_KERNEL}"
else
	KERNEL_ART="${ATV_KERNEL_ART:-$ROOT/build/android-tv-kernel/bzImage-baikal}"
fi
KERNEL_LOG="${ATV_KERNEL_LOG:-$ROOT/tmp/android-tv-kernel-build.log}"
RELEASE_LOG="${ATV_RELEASE_LOG:-$ROOT/tmp/android-tv-release-build.log}"
PKG="$ROOT/build/android-tv-dist/Android-TV-for-PS4.pkg"

STAGES=()
if [[ $# -eq 0 ]]; then
	STAGES=(kernel release)
else
	STAGES=("$@")
fi

run_kernel() {
	# shellcheck source=lib/atv-kernel-timing.sh
	source "$ROOT/scripts/lib/atv-kernel-timing.sh"
	atv_live_banner "Stage: kernel (bzImage-baikal, crashniels v60)" "$KERNEL_LOG"
	mkdir -p "$(dirname "$KERNEL_LOG")"
	local hint_mode=fast1
	[[ "${ATV_KERNEL_FAST:-1}" == 0 ]] && hint_mode=fast0
	echo "Kernel wait hint (for agents):"
	atv_kernel_timing_wait_hint "$ROOT" "$hint_mode" || true
	atv_live_poll_start "kernel" "$KERNEL_LOG" kernel "$KERNEL_ART"
	local start_s end_s elapsed_ms rc=0
	start_s=$(date +%s)
	set +e
	bash "$ROOT/scripts/android-tv-kernel-docker-run.sh" "$KERNEL_LOG"
	rc=$?
	set -e
	end_s=$(date +%s)
	elapsed_ms=$(( (end_s - start_s) * 1000 ))
	atv_live_poll_stop
	local crc="" bytes=""
	if [[ -f "$KERNEL_ART" ]]; then
		bytes=$(wc -c <"$KERNEL_ART" | tr -d ' ')
		crc=$(python3 -c "import zlib; d=open('$KERNEL_ART','rb').read(); print(f'0x{zlib.crc32(d):08x}')")
	fi
	local sid="${ATV_KERNEL_TIMING_ID:-kernel-$(date -u +%Y%m%d-%H%M%S)}"
	local result=ok
	[[ "$rc" -eq 0 && -f "$KERNEL_ART" ]] || result=fail
	atv_kernel_timing_record "$ROOT" "$sid" "$elapsed_ms" "$result" \
		"ATV_KERNEL_FAST=${ATV_KERNEL_FAST:-1}" "$crc" "$bytes" || true
	echo "Kernel wall time: $((elapsed_ms / 1000))s (${elapsed_ms} ms) result=$result"
	if [[ "$rc" -ne 0 ]] || [[ ! -f "$KERNEL_ART" ]]; then
		atv_live_done fail "Kernel build failed (exit $rc) — see $KERNEL_LOG"
		return "$rc"
	fi
	atv_live_done ok "Kernel: $KERNEL_ART ($bytes bytes)"
	sha256sum "$KERNEL_ART" 2>/dev/null || shasum -a 256 "$KERNEL_ART"
	echo "CRC32 $crc"
}

# shellcheck source=lib/atv-payload-preflight.sh
source "$ROOT/scripts/lib/atv-payload-preflight.sh" 2>/dev/null || true
# shellcheck source=lib/atv-boot-profile.sh
source "$ROOT/scripts/lib/atv-boot-profile.sh"

sync_assets() {
	# Always re-apply android-pro bootargs/vram first (blocks R2 leftovers).
	atv_boot_profile_sync_assets "$ROOT"
	if [[ -f "$KERNEL_ART" ]]; then
		mkdir -p "$ASSETS"
		cp -f "$KERNEL_ART" "$ASSETS/bzImage-baikal" 2>/dev/null || cat "$KERNEL_ART" >"$ASSETS/bzImage-baikal"
		python3 -c "import zlib; d=open('$ASSETS/bzImage-baikal','rb').read(); open('$(dirname "$KERNEL_ART")/.kernel-baikal-crc','w').write(f'0x{zlib.crc32(d):08x}\n')"
		echo "Synced → $ASSETS/bzImage-baikal ($(wc -c <"$ASSETS/bzImage-baikal") bytes)"
	elif [[ ! -f "$ASSETS/bzImage-baikal" ]]; then
		echo "Missing $KERNEL_ART and $ASSETS/bzImage-baikal — run kernel stage or restore Android bzImage" >&2
		exit 1
	fi
	atv_boot_profile_assert_clean "$ROOT"
	atv_boot_inputs_sync_from_assets "$ROOT"
}

ensure_payload_crcs() {
	# shellcheck source=lib/atv-payload-preflight.sh
	source "$ROOT/scripts/lib/atv-payload-preflight.sh"
	# shellcheck source=lib/atv-boot-profile.sh
	source "$ROOT/scripts/lib/atv-boot-profile.sh"
	atv_boot_profile_sync_assets "$ROOT"
	atv_boot_profile_assert_clean "$ROOT"
	atv_boot_inputs_sync_from_assets "$ROOT"
	set +e
	atv_baikal_no_earlycon_preflight "$ROOT"
	atv_payload_assets_preflight "$ROOT"
	local rc=$?
	set -e
	if [[ "$rc" -ne 0 ]]; then
		if [[ "$(uname -s)" == Darwin ]]; then
			echo "payload preflight: still stale after sync — Docker release will rebuild boot-payload.bin" >&2
		elif [[ -d "$ROOT/build/android-tv-prepared/payload" ]]; then
			echo "Refreshing boot payload CRCs to match assets…"
			bash "$ROOT/scripts/android-tv-payload-only-rebuild.sh"
			atv_baikal_no_earlycon_preflight "$ROOT"
			atv_payload_assets_preflight "$ROOT"
		else
			echo "payload preflight: boot-inputs.h stale — full release will regenerate CRCs"
		fi
	fi
}

# b287 rule: ATV_BUILD_ID must be exactly 15 chars (like "1.1-b281-quota2") and
# ATV_APP_VER 5 chars. Longer stamps grew the bundled GoldHEN payload (+32 B) and
# b283-b286 all died before /init on the Baikal Pro. Never bypass this.
atv_build_stamp_guard() {
	local h="$ROOT/releases/release-1.0/source/build-id.h" id ver
	id=$(sed -n 's/^#define ATV_BUILD_ID "\(.*\)"$/\1/p' "$h")
	ver=$(sed -n 's/^#define ATV_APP_VER "\(.*\)"$/\1/p' "$h")
	if [[ ${#id} -ne 15 || ! "$id" =~ $ATV_STAMP_REGEX ]]; then
		echo "ERROR: ATV_BUILD_ID '$id' is ${#id} chars; must be exactly 15 (1.1-bNNN-xxxxxx). Longer stamps broke boot (b283-b286)." >&2
		exit 3
	fi
	if [[ ${#ver} -ne $ATV_APP_VER_LEN ]]; then
		echo "ERROR: ATV_APP_VER '$ver' must be 5 chars (e.g. 01.97)." >&2
		exit 3
	fi
	echo "build stamp OK: $id / $ver"
}

# b290 rule: boot dies when the initramfs or the bundled payload grows past the
# largest proven-booting size (values: scripts/atv-boot-limits.env). Root cause
# still open — refuse to ship until it is fixed.
# ATV_ALLOW_SIZE_GROWTH=1 only for deliberate diagnostic builds.
atv_size_ceiling_guard() {
	local phase="$1" initrd="$ROOT/build/android-tv-assets/initramfs.cpio.xz" n pl
	[[ "${ATV_ALLOW_SIZE_GROWTH:-0}" == 1 ]] && { echo "size ceiling: OVERRIDDEN (diagnostic build, do not ship)"; return 0; }
	if [[ "$phase" == pre ]]; then
		n=$(wc -c <"$initrd" | tr -d ' ')
		if (( n > ATV_LIMIT_INITRD_BYTES )); then
			echo "ERROR: initramfs is $n B > $ATV_LIMIT_INITRD_BYTES B (largest proven-booting). b288/b290 died past this size." >&2
			exit 3
		fi
		echo "initramfs size OK: $n B <= $ATV_LIMIT_INITRD_BYTES B"
	else
		pl=$(grep -m1 'Bundled GoldHEN payload' "$ROOT/tmp/android-tv-release-build.log" 2>/dev/null | sed -E 's/.*payload: ([0-9]+) bytes.*/\1/')
		if [[ -z "$pl" || "$pl" -gt "$ATV_LIMIT_PAYLOAD_BYTES" ]]; then
			echo "ERROR: bundled payload ${pl:-unknown} B > $ATV_LIMIT_PAYLOAD_BYTES B (largest proven-booting). Do NOT ship this PKG." >&2
			rm -f "$PKG"
			exit 3
		fi
		echo "payload size OK: $pl B <= $ATV_LIMIT_PAYLOAD_BYTES B"
	fi
}

run_release() {
	atv_build_stamp_guard
	atv_size_ceiling_guard pre
	[[ -f "$ASSETS/bzImage-baikal" ]] || sync_assets
	ensure_payload_crcs
	# shellcheck source=lib/atv-runtime-preflight.sh
	source "$ROOT/scripts/lib/atv-runtime-preflight.sh"
	atv_runtime_preflight "$ROOT"
	atv_live_banner "Stage: release (initramfs repack + linux.elf + PKG)" "$RELEASE_LOG"
	mkdir -p "$(dirname "$RELEASE_LOG")"
	atv_live_poll_start "release" "$RELEASE_LOG" release "$PKG"
	set +e
	bash "$ROOT/scripts/android-tv-docker-release.sh" "$RELEASE_LOG"
	rc=$?
	set -e
	atv_live_poll_stop
	if [[ "$rc" -ne 0 ]] || [[ ! -f "$PKG" ]]; then
		atv_live_done fail "Release failed (exit $rc) — see $RELEASE_LOG"
		return "$rc"
	fi
	atv_size_ceiling_guard post
	atv_live_done ok "PKG: $PKG ($(wc -c <"$PKG") bytes)"
	ls -la "$PKG"
}

run_payload() {
	atv_live_banner "Stage: payload only (boot-payload.bin + CRCs)" "$ROOT/tmp/android-tv-payload.log"
	bash "$ROOT/scripts/android-tv-payload-only-rebuild.sh" 2>&1 | tee "$ROOT/tmp/android-tv-payload.log"
}

run_upload() {
	[[ -f "$PKG" ]] || { echo "Missing $PKG — run release first" >&2; exit 1; }
	atv_live_banner "Stage: upload (FTP to PS4)" "$ROOT/tmp/android-tv-upload.log"
	bash "$ROOT/scripts/android-tv-upload-pkg.sh" 2>&1 | tee "$ROOT/tmp/android-tv-upload.log"
}

for stage in "${STAGES[@]}"; do
	case "$stage" in
	kernel) run_kernel ;;
	release)
		# Always sync+assert android-pro (no silent skip — b240 R2 leftover lesson).
		sync_assets
		run_release
		;;
	upload) run_upload ;;
	payload) run_payload ;;
	all)
		run_kernel
		sync_assets
		run_release
		;;
	*)
		echo "Unknown stage: $stage (kernel | release | upload | all)" >&2
		exit 2
		;;
	esac
done

echo ""
echo "Done. Tail logs: tail -f $KERNEL_LOG $RELEASE_LOG"