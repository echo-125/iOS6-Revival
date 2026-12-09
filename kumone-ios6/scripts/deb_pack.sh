#!/usr/bin/env bash
set -euo pipefail

args=("$@")
staging=""
for ((i = 0; i < ${#args[@]}; i++)); do
	if [[ "${args[$i]}" == "-b" && $((i + 1)) -lt ${#args[@]} ]]; then
		staging="${args[$((i + 1))]}"
		break
	fi
done

if [[ -z "$staging" || ! -d "$staging" ]]; then
	echo "deb_pack.sh: could not locate staging directory in args: $*" >&2
	exit 1
fi

mkdir -p "$(dirname "${args[${#args[@]}-1]}")"

exec fakeroot -- bash -c '
	set -euo pipefail
	staging="$1"
	shift
	find "$staging" -type d -exec chmod 0755 {} +
	find "$staging" -type f -exec chmod 0644 {} +
	find "$staging" -type f -name '*.dylib' -exec chmod 0755 {} +
	if [[ -f "$staging/DEBIAN/postinst" ]]; then
		chmod 0755 "$staging/DEBIAN/postinst"
	fi
	if [[ -f "$staging/DEBIAN/postrm" ]]; then
		chmod 0755 "$staging/DEBIAN/postrm"
	fi
	for exe in "$staging"/Applications/*.app/*; do
		if [[ -f "$exe" && "$(basename "$exe")" == "$(basename "$(dirname "$exe")" .app)" ]]; then
			chmod 0755 "$exe"
		fi
	done
	exec /root/theos/vendor/dm.pl/dm.pl "$@"
' _ "$staging" "$@"
