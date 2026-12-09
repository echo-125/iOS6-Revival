#!/usr/bin/env bash
# DrvFS 权限门禁的解法：套一层 fakeroot，把权限归一化后再交给 dm.pl。
# 本机工作区在 /mnt/d（DrvFS），目录权限是 0777，不加这一层会报
#   dm.pl: bad permissions 777
# 用 $THEOS 定位 dm.pl，不写死路径。
set -euo pipefail

if [[ -z "${THEOS:-}" || ! -d "$THEOS" ]]; then
	echo "deb_pack.sh: \$THEOS 未设置或不存在（当前：'${THEOS:-<empty>}'）" >&2
	echo "  export THEOS=/root/theos  然后再试" >&2
	exit 1
fi
DMPL="$THEOS/vendor/dm.pl/dm.pl"
if [[ ! -f "$DMPL" ]]; then
	echo "deb_pack.sh: 找不到 $DMPL，Theos 可能没初始化子模块（git submodule update --init）" >&2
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
