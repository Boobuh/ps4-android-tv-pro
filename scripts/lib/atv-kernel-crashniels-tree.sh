# shellcheck shell=bash
# Sourced by android-tv-kernel-baikal-build.sh — reuse cached crashniels git tree on disk.
ATV_KERNEL_BRANCH="${ATV_KERNEL_BRANCH:-ps4-linux-6.15.y-baikal}"
ATV_KERNEL_REMOTE="${ATV_KERNEL_REMOTE:-https://github.com/crashniels/linux.git}"

atv_kernel_tree_paths() {
	local root="${1:?repo root}"
	ATV_REPO_ROOT="${root}"
	ARTIFACT_ROOT="${root}/build/android-tv-kernel"
	DEPS="${ARTIFACT_ROOT}/deps/crashniels-linux"
	PATCH_STAMP="${ARTIFACT_ROOT}/.patch-stamp"
	# Out-of-tree build objects (incremental make between runs)
	BUILD_ROOT="${ARTIFACT_ROOT}/build-out"
	# shellcheck disable=SC2034  # read by the sourcing build script
	OUT="${BUILD_ROOT}/arch/x86/boot/bzImage"
	REPO_REL="${root}/releases/release-1.0"
}

# Kernel make O= creates a "source" symlink back to the src tree. Host bind mounts
# under /Users/Shared (and docker -v of build/android-tv-kernel) are often owned by
# another uid → "ln: failed to create symbolic link 'source': Permission denied"
# then outputmakefile Error 1 / auto.conf.cmd Error 2. Docker builds MUST use
# /var/tmp docker volumes (see android-tv-kernel-docker-run.sh).
atv_kernel_assert_build_root_ok() {
	local deps="${1:-$DEPS}"
	local out="${2:-$BUILD_ROOT}"
	local in_docker=false
	[[ -f /.dockerenv ]] || [[ "${KERNEL_SRC_IN_CONTAINER:-}" == 1 ]] && in_docker=true

	if $in_docker && [[ "${ATV_KERNEL_DOCKER_TREE:-1}" == 1 ]]; then
		case "$out" in
		/var/tmp/atv-kernel-build-out | /var/tmp/atv-kernel-build-out/*) ;;
		*)
			echo "ERROR: Docker kernel O= must be /var/tmp/atv-kernel-build-out (got: $out)" >&2
			echo "  Host bind-mount O= cannot create the 'source' symlink (Permission denied)." >&2
			echo "  Use: bash scripts/android-tv-kernel-docker-run.sh" >&2
			return 1
			;;
		esac
		case "$deps" in
		/var/tmp/atv-crashniels-linux | /var/tmp/atv-crashniels-linux/*) ;;
		*)
			echo "ERROR: Docker kernel DEPS must be /var/tmp/atv-crashniels-linux (got: $deps)" >&2
			echo "  Use: bash scripts/android-tv-kernel-docker-run.sh" >&2
			return 1
			;;
		esac
	fi

	# Refuse common wrong O= even outside the docker-tree flag.
	case "$out" in
	*/build/android-tv-kernel | */build/android-tv-kernel/ | \
	*/build/android-tv-kernel/deps/* | \
	/work/build/android-tv-kernel/*)
		# Allow .../build/android-tv-kernel/build-out on native Linux only.
		if [[ "$out" != */build/android-tv-kernel/build-out && "$out" != */build/android-tv-kernel/build-out/* ]]; then
			echo "ERROR: refusing kernel O=$out" >&2
			echo "  That path is the artifact/deps tree, not an out-of-tree build dir." >&2
			echo "  Docker: O=/var/tmp/atv-kernel-build-out via scripts/android-tv-kernel-docker-run.sh" >&2
			echo "  Linux:  O=build/android-tv-kernel/build-out" >&2
			return 1
		fi
		;;
	esac

	mkdir -p "$out"
	# Prove we can create/replace the Makefile "source" symlink before make does.
	if ! ln -sfn "$deps" "$out/.atv-source-link-test" 2>/dev/null; then
		echo "ERROR: cannot create symlink in O=$out (Permission denied / read-only)." >&2
		echo "  Fix ownership or use Docker volumes via scripts/android-tv-kernel-docker-run.sh" >&2
		return 1
	fi
	rm -f "$out/.atv-source-link-test"
	return 0
}

# Fingerprint patch set + pinned kernel branch HEAD (skips reset/repatch when unchanged).
atv_kernel_patch_fingerprint() {
	local rel="${1:-$REPO_REL}"
	local deps="${2:-$DEPS}"
	{
		echo "policy=crashniels-slices-v8"
		git -C "$deps" rev-parse HEAD 2>/dev/null || echo "no-head"
		find "$rel/kernel" -type f \( -name '*.patch' -o -name 'config' -o -name '*.fragment' -o -name '*.c' -o -name '*.h' -o -name '*.txt' \) -print0 2>/dev/null \
			| sort -z | xargs -0 shasum -a 256 2>/dev/null
		shasum -a 256 \
			"${ATV_REPO_ROOT}/scripts/android-tv-kernel-baikal-build.sh" \
			"${ATV_REPO_ROOT}/scripts/lib/atv-kernel-patch-flow.sh" \
			"${ATV_REPO_ROOT}/scripts/lib/atv-kernel-crashniels-tree.sh" 2>/dev/null
	} | shasum -a 256 | awk '{print $1}'
}

atv_kernel_stamp_matches() {
	[[ -f "${PATCH_STAMP}" ]] || return 1
	[[ "$(cat "$PATCH_STAMP")" == "$(atv_kernel_patch_fingerprint)" ]]
}

atv_kernel_write_patch_stamp() {
	mkdir -p "$ARTIFACT_ROOT"
	atv_kernel_patch_fingerprint >"$PATCH_STAMP"
	echo "ATV kernel: wrote patch stamp $(cat "$PATCH_STAMP")"
}

atv_kernel_tree_bpcie_corrupt() {
	local deps="$1"
	[[ -f "$deps/drivers/ps4/ps4-bpcie.c" ]] || return 1
	local bpcie_lines bpcie_dup
	bpcie_lines=$(wc -l <"$deps/drivers/ps4/ps4-bpcie.c")
	bpcie_dup=$(grep -c '^static void bpcie_msi_unmask' "$deps/drivers/ps4/ps4-bpcie.c" || true)
	[[ "$bpcie_lines" -gt 750 || "${bpcie_dup:-0}" -gt 1 ]]
}

atv_kernel_tree_ps4_corrupt() {
	local deps="$1"
	[[ -f "$deps/arch/x86/platform/ps4/ps4.c" ]] || return 1
	local n
	n=$(grep -c '^void __init x86_ps4_early_setup(void)' "$deps/arch/x86/platform/ps4/ps4.c" || true)
	[[ "${n:-0}" -gt 1 ]]
}

atv_kernel_tree_dirty() {
	atv_kernel_tree_bpcie_corrupt "$1" || atv_kernel_tree_ps4_corrupt "$1"
}

atv_kernel_tree_ensure() {
	local deps="$1"
	mkdir -p "$(dirname "$deps")"
	if [[ ! -d "$deps/.git" ]]; then
		echo "ATV kernel: first-time clone → $deps (one-time; reused on later builds)"
		git clone --filter=blob:none --branch "$ATV_KERNEL_BRANCH" --single-branch \
			"$ATV_KERNEL_REMOTE" "$deps"
	else
		echo "ATV kernel: reusing cached tree $deps ($(git -C "$deps" rev-parse --short HEAD 2>/dev/null || echo '?'))"
	fi

	if atv_kernel_tree_dirty "$deps"; then
		echo "ATV kernel: corrupt tree (ps4-bpcie.c or ps4.c) — git reset --hard"
		git -C "$deps" reset --hard HEAD
		git -C "$deps" clean -fdx
	fi
	if atv_kernel_tree_dirty "$deps"; then
		if [[ "${ATV_KERNEL_RECLONE:-}" == 1 ]]; then
			echo "ATV kernel: ATV_KERNEL_RECLONE=1 — removing corrupt tree and re-cloning"
			if rm -rf "$deps" 2>/dev/null; then
				git clone --filter=blob:none --branch "$ATV_KERNEL_BRANCH" --single-branch \
					"$ATV_KERNEL_REMOTE" "$deps"
			else
				echo "ERROR: cannot rm $deps (volume busy) — reset failed; recreate volume:"
				echo "  docker volume rm -f atv-kernel-src   # then re-run kernel build"
				exit 1
			fi
		else
			echo "ERROR: corrupt ps4-bpcie.c after reset — try:"
			echo "  docker volume rm -f atv-kernel-src && bash scripts/android-tv-kernel-docker-run.sh"
			exit 1
		fi
	fi

	if [[ "${ATV_KERNEL_FAST:-1}" == 1 ]] && atv_kernel_stamp_matches; then
		echo "ATV kernel: fast path — reused patched tree (stamp $(cat "$PATCH_STAMP"))"
		return 0
	fi

	if [[ "${ATV_KERNEL_FETCH:-0}" == 1 ]]; then
		echo "ATV kernel: fetch origin $ATV_KERNEL_BRANCH (ATV_KERNEL_FETCH=1)"
		git -C "$deps" fetch --depth 1 origin "$ATV_KERNEL_BRANCH"
		git -C "$deps" checkout --detach FETCH_HEAD 2>/dev/null \
			|| git -C "$deps" checkout --detach "origin/$ATV_KERNEL_BRANCH" 2>/dev/null || true
	else
		git -C "$deps" checkout --detach HEAD 2>/dev/null || true
	fi

	echo "ATV kernel: refresh tree (patches or upstream changed; set ATV_KERNEL_FAST=0 to always reset)"
	git -C "$deps" reset --hard HEAD
	git -C "$deps" clean -fdx
	if ! git -C "$deps" diff --quiet HEAD; then
		# macOS /Users/Shared (case-insensitive): git can keep “phantom” case-only diffs.
		git -C "$deps" checkout -f HEAD 2>/dev/null || true
		git -C "$deps" clean -ffdx 2>/dev/null || true
	fi
	if ! git -C "$deps" diff --quiet HEAD && [[ "${ATV_KERNEL_ALLOW_DIRTY_RESET:-}" != 1 ]]; then
		echo "ERROR: kernel tree still dirty after reset (shared Mac volume?)"
		git -C "$deps" status -sb | head -20
		echo "  Retry: ATV_KERNEL_ALLOW_DIRTY_RESET=1 bash scripts/android-tv-kernel-docker-run.sh"
		exit 1
	fi
	if ! git -C "$deps" diff --quiet HEAD; then
		echo "WARNING: tree looks dirty (casefold); continuing with ATV_KERNEL_ALLOW_DIRTY_RESET"
	fi
}