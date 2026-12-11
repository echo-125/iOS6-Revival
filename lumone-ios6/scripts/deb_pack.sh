#!/usr/bin/env bash
# DrvFS (0777) workaround: normalise permissions under fakeroot, then dm.pl.
set -euo pipefail

if [[ -z "${THEOS:-}" || ! -d "$THEOS" ]]; then
	echo "deb_pack.sh: \$THEOS not set" >&2
	exit 1
fi
DMPL="$THEOS/vendor/dm.pl/dm.pl"
[[ -f "$DMPL" ]] || { echo "deb_pack.sh: missing $DMPL" >&2; exit 1; }

args=("$@")
staging=""
for ((i = 0; i < ${#args[@]}; i++)); do
	if [[ "${args[$i]}" == "-b" && $((i + 1)) -lt ${#args[@]} ]]; then
		staging="${args[$((i + 1))]}"
		break
	fi
done
[[ -n "$staging" && -d "$staging" ]] || {
	echo "deb_pack.sh: no staging dir in args: $*" >&2; exit 1; }

mkdir -p "$(dirname "${args[${#args[@]}-1]}")"

exec fakeroot -- bash -c '
	set -euo pipefail
	dmpl="$1"; staging="$2"; shift 2
	find "$staging" -type d -exec chmod 0755 {} +
	find "$staging" -type f -exec chmod 0644 {} +
	for s in "$staging/DEBIAN/postinst" "$staging/DEBIAN/postrm" "$staging/DEBIAN/prerm"; do
		[ -f "$s" ] && chmod 0755 "$s"
	done
	# The executable may live under Applications/ or the data partition.
	for exe in "$staging"/Applications/*.app/* "$staging"/var/mobile/LegacyApps/*.app/*; do
		[ -f "$exe" ] || continue
		if [ "$(basename "$exe")" = "$(basename "$(dirname "$exe")" .app)" ]; then
			chmod 0755 "$exe"
		fi
	done
	exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
