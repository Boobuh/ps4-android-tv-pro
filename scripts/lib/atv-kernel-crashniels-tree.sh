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
	OUT="${BUILD_ROOT}/arch/x86/boot/bzImage"
	REPO_REL="${root}/releases/release-1.0"
}

# Fingerprint patch set + pinned kernel branch HEAD (skips reset/repatch when unchanged).
atv_kernel_patch_fingerprint() {
	local rel="${1:-$REPO_REL}"
	local deps="${2:-$DEPS}"
	{
		echo "policy=crashniels-slices-v6"
		git -C "$deps" rev-parse HEAD 2>/dev/null || echo "no-head"
		find "$rel/kernel" -type f \( -name '*.patch' -o -name 'config' -o -name '*.fragment' -o -name '*.c' -o -name '*.h' \) -print0 2>/dev/null \
			| sort -z | xargs -0 shasum -a 256 2>/dev/null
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

	if atv_kernel_tree_bpcie_corrupt "$deps"; then
		if [[ "${ATV_KERNEL_RECLONE:-}" == 1 ]]; then
			echo "ATV kernel: ATV_KERNEL_RECLONE=1 — removing corrupt tree and re-cloning"
			rm -rf "$deps"
			git clone --filter=blob:none --branch "$ATV_KERNEL_BRANCH" --single-branch \
				"$ATV_KERNEL_REMOTE" "$deps"
		else
			echo "ERROR: corrupt ps4-bpcie.c in cached tree — fix with:"
			echo "  ATV_KERNEL_RECLONE=1 bash scripts/android-tv-kernel-docker-run.sh"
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
		echo "ERROR: kernel tree still dirty after reset"
		git -C "$deps" status -sb | head -20
		exit 1
	fi
}