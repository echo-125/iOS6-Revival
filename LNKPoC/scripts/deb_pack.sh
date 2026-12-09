#!/usr/bin/env bash
set -euo pipefail

# Locate dm.pl through $THEOS; never hardcode a theos path.
if [[ -z "${THEOS:-}" || ! -d "$THEOS" ]]; then
	echo "deb_pack.sh: \$THEOS 未设置或不存在（当前：'${THEOS:-<empty>}'）" >&2
	echo "  export THEOS=/path/to/theos  然后再试" >&2
	exit 1
fi
DMPL="$THEOS/vendor/dm.pl/dm.pl"
if [[ ! -f "$DMPL" ]]; then
	echo "deb_pack.sh: 找不到 $DMPL，Theos 可能没初始化子模块" >&2
	exit 1
fi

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

# DrvFS reports 0777 for everything, so normalise permissions under fakeroot
# before dm.pl sees them.
exec fakeroot -- bash -c '
	set -euo pipefail
	dmpl="$1"
	staging="$2"
	shift 2
	find "$staging" -type d -exec chmod 0755 {} +
	find "$staging" -type f -exec chmod 0644 {} +
	if [[ -f "$staging/DEBIAN/postinst" ]]; then
		chmod 0755 "$staging/DEBIAN/postinst"
	fi
	for exe in "$staging"/Applications/*.app/*; do
		if [[ -f "$exe" && "$(basename "$exe")" == "$(basename "$(dirname "$exe")" .app)" ]]; then
			chmod 0755 "$exe"
		fi
	done
	exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
