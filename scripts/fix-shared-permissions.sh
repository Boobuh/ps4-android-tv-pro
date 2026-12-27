#!/usr/bin/env bash
# Make the PS4 repos read/write for every local account (Apple + oleh), and keep
# new files that way via an inheritable ACL on every directory.
# Run once with admin rights:  sudo bash scripts/fix-shared-permissions.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
ACE="everyone allow list,add_file,search,add_subdirectory,delete_child,readattr,writeattr,readextattr,writeextattr,readsecurity,file_inherit,directory_inherit"
for d in /Users/Shared/dev/ps4-android-tv-pro /Users/Shared/dev/ps4-linux-pro; do
	[[ -d "$d" ]] || continue
	echo "== $d"
	chmod -R a+rwX "$d"
	# inheritable ACL on directories (files inherit it on creation)
	find "$d" -type d -exec chmod +a "$ACE" {} + 2>/dev/null || true
	# private keys must stay owner-only or ssh refuses them (and they grant root on the PS4)
	[[ -d "$d/tools/ssh" ]] && { chmod -R -a "$ACE" "$d/tools/ssh" 2>/dev/null || true; chmod 700 "$d/tools/ssh"; find "$d/tools/ssh" -type f ! -name '*.pub' ! -name known_hosts -exec chmod 600 {} +; }
	echo "   done: $(find "$d" ! -perm -o+w 2>/dev/null | wc -l | tr -d ' ') entries still not world-writable"
done
# git refuses repos owned by another user; trust both for every account that runs this
for u in Apple oleh; do
	h=$(dscl . -read "/Users/$u" NFSHomeDirectory 2>/dev/null | awk '{print $2}') || continue
	[[ -d "$h" ]] || continue
	for d in /Users/Shared/dev/ps4-android-tv-pro /Users/Shared/dev/ps4-linux-pro; do
		grep -qx "$d" <<<"$(sudo -u "$u" git config --global --get-all safe.directory 2>/dev/null)" ||
			sudo -u "$u" git config --global --add safe.directory "$d"
	done
done
echo "OK"
