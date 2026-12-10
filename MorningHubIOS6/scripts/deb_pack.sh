#!/usr/bin/env bash
# DrvFS 权限门禁的解法：套一层 fakeroot，把权限归一化后再交给 dm.pl。
# 本机工作区在 /mnt/d（DrvFS），目录权限是 0777，不加这一层会报
#   dm.pl: bad permissions 777
# 用 $THEOS 定位 dm.pl，不写死路径。
#
# 本项目 App 装在 /var/mobile/LegacyApps（数据分区），所以可执行文件的
# 定位不能只看 /Applications，必须覆盖整个 staging 树里的所有 *.app。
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

	# 1) 先全部归一化成 0755/0644，抹掉 DrvFS 的 0777。
	find "$staging" -type d -exec chmod 0755 {} +
	find "$staging" -type f -exec chmod 0644 {} +

	# 2) DEBIAN 维护脚本必须是可执行（dm.pl 会校验 >=0555）。
	if [[ -d "$staging/DEBIAN" ]]; then
		for script in preinst postinst prerm postrm; do
			if [[ -f "$staging/DEBIAN/$script" ]]; then
				chmod 0755 "$staging/DEBIAN/$script"
			fi
		done
	fi

	# 3) 每个 *.app 里「名字等于 bundle 名」的那个文件是可执行文件。
	#    不要用 -perm -u+x 判断：DrvFS 上解包/写入后每个文件都报 0777，
	#    按权限挑会挑中 Info.plist。
	while IFS= read -r -d "" appdir; do
		bin="$appdir/$(basename "$appdir" .app)"
		if [[ -f "$bin" ]]; then
			chmod 0755 "$bin"
		fi
		# P3 的 CLI（mh_sync / mh_alarmd）直接放在 .app 根目录，
		# 不是 Helpers 子目录 —— 早期只扫 Helpers 会让它们拿到 0644，
		# 装到设备上 launchd 拉不起来（Permission denied）。
		for cli in mh_sync mh_alarmd; do
			if [[ -f "$appdir/$cli" ]]; then
				chmod 0755 "$appdir/$cli"
			fi
		done
		if [[ -d "$appdir/Helpers" ]]; then
			find "$appdir/Helpers" -type f -exec chmod 0755 {} +
		fi
	done < <(find "$staging" -type d -name "*.app" -print0)

	# 4) 打包进 usr/bin 的命令行小工具（P3）。
	if [[ -d "$staging/usr/bin" ]]; then
		find "$staging/usr/bin" -type f -exec chmod 0755 {} +
	fi
	if [[ -d "$staging/Library/LaunchDaemons" ]]; then
		find "$staging/Library/LaunchDaemons" -type f -exec chmod 0644 {} +
	fi

	exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
