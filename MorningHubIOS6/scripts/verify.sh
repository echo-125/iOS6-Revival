#!/bin/bash
# 静态门禁：架构、最低版本、签名、包格式、iOS 7+ 符号。
#
# 本项目 App 装在 /var/mobile/LegacyApps（数据分区），不是 /Applications，
# 所以定位可执行文件时先看数据分区路径，再回落到 /Applications（兼容旧包）。
#
# 五项必须全绿：
#   ARM V7 EXECUTE PIE / version 6.0 sdk 6.1 / Hash choices=sha1 /
#   禁用符号全 0 / data compression gz
#
# 注意：必须验从 .deb 解出来的二进制。.theos/obj/ 里那份是未签名的，验它会给出误导性结果。
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
for t in "$OTOOL" "$LDID"; do
	[ -x "$t" ] || { echo "缺少 $t —— 先按 skill 第 0 步装好工具链" >&2; exit 1; }
done
DEB=$(ls -t "$R"/packages/*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "没有 .deb，先 make package" >&2; exit 1; }
echo "=== deb: $DEB ==="

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX")
dpkg-deb -x "$DEB" "$T"

# 按「可执行文件名 == .app 目录名」定位二进制。
# 不要用 -perm -u+x 判断：在 /mnt/d 这类 DrvFS 挂载上，解包出来的每个文件都被报成 0777，
# 按权限挑会挑中 Info.plist。
APP=$(find "$T/var/mobile/LegacyApps" -maxdepth 1 -name '*.app' 2>/dev/null | head -1)
if [ -z "$APP" ]; then
	APP=$(find "$T/Applications" -maxdepth 1 -name '*.app' 2>/dev/null | head -1)
fi
[ -n "$APP" ] || { echo "deb 里既没有 var/mobile/LegacyApps/*.app 也没有 Applications/*.app" >&2
	rm -rf "$T"; exit 1; }
BIN="$APP/$(basename "$APP" .app)"
PLIST="$APP/Info.plist"
[ -f "$BIN" ] || { echo "找不到可执行文件 $BIN" >&2; rm -rf "$T"; exit 1; }

echo "=== 安装路径（期望数据分区 var/mobile/LegacyApps）==="
echo "$APP" | sed "s|^$T||"

# ---------------------------------------------------------------------------
# 三个二进制都要过同样的门禁：App 本体 + mh_sync + mh_alarmd
# ---------------------------------------------------------------------------
check_binary() {
	local label="$1"
	local bin="$2"

	if [ ! -f "$bin" ]; then
		printf '  %-12s 缺失！\n' "$label"
		return 1
	fi

	echo
	echo "--- $label ---"
	printf '  %-12s ' "mach-o:"
	$OTOOL -hv "$bin" | tail -1 | awk '{print $3, $5, $NF}'

	printf '  %-12s ' "version:"
	$OTOOL -l "$bin" | grep -A 3 LC_VERSION_MIN | grep -E 'version|sdk' \
		| tr -d ' ' | tr '\n' ' '
	echo

	printf '  %-12s ' "sign:"
	$LDID -h "$bin" 2>&1 | grep 'Hash choices' | tr -d ' '

	printf '  %-12s ' "iOS7+符号:"
	local bad=0
	for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView \
		NSLayoutConstraint CIQRCodeGenerator UIAlertController; do
		local n=$($OTOOL -oV "$bin" 2>/dev/null | grep -c "$sym" || true)
		if [ "$n" -ne 0 ]; then
			printf '%s=%s ' "$sym" "$n"
			bad=1
		fi
	done
	[ "$bad" -eq 0 ] && printf '全 0'
	echo

	printf '  %-12s ' "体积:"
	ls -l "$bin" | awk '{printf "%.1f KB\n", $5/1024}'
}

echo
echo "=========================================================="
echo "=== 二进制门禁（App + mh_sync + mh_alarmd）==="
echo "=========================================================="

BIN="$APP/$(basename "$APP" .app)"
SYNC_BIN="$APP/mh_sync"
ALARMD_BIN="$APP/mh_alarmd"

check_binary "MorningHubIOS6" "$BIN"
check_binary "mh_sync" "$SYNC_BIN"
check_binary "mh_alarmd" "$ALARMD_BIN"

echo
echo "=== Info.plist ==="
for key in CFBundleIdentifier CFBundleExecutable MinimumOSVersion; do
	printf '%s = ' "$key"
	xmllint --xpath "string(//key[text()='$key']/following-sibling::string[1])" "$PLIST" 2>&1
	echo
done
printf 'CFBundleURLSchemes = '
xmllint --xpath "string(//key[text()='CFBundleURLSchemes']/following-sibling::array[1]/string[1])" "$PLIST" 2>&1
echo
printf 'UIBackgroundModes = '
xmllint --xpath "string(//key[text()='UIBackgroundModes']/following-sibling::array[1]/string[1])" "$PLIST" 2>&1
echo

echo "=== postinst / prerm（在 control.tar.gz 里，dpkg-deb -x 不会解出来）==="
CTRL=$(mktemp -d "$R/.theos/ctrl.XXXXXX")
dpkg-deb -e "$DEB" "$CTRL" 2>/dev/null
# 权限必须从 tar 里读：解到 DrvFS 上以后每个文件都被报成 0777，读磁盘只会得到假结果。
TARLIST=$(ar p "$DEB" control.tar.gz 2>/dev/null | tar tzvf - 2>/dev/null)
if [ -f "$CTRL/postinst" ]; then
	printf '  postinst CRLF 计数（期望 0）: %s\n' "$(grep -c $'\r' "$CTRL/postinst" || true)"
	printf '  postinst 包内权限（期望 0755）: %s\n' \
		"$(printf '%s\n' "$TARLIST" | grep 'postinst$' | awk '{print $1}')"
	grep -q 'ln -sfn' "$CTRL/postinst" && echo "  postinst 含软链命令          : 是" || echo "  postinst 含软链命令          : 否"
	grep -q 'uicache' "$CTRL/postinst" && echo "  postinst 含 uicache          : 是" || echo "  postinst 含 uicache          : 否"
	grep -q 'LegacyApps' "$CTRL/postinst" && echo "  postinst 指向数据分区        : 是" || echo "  postinst 指向数据分区        : 否"
else
	echo "  缺少 DEBIAN/postinst" >&2
fi
if [ -f "$CTRL/prerm" ]; then
	printf '  prerm CRLF 计数（期望 0）    : %s\n' "$(grep -c $'\r' "$CTRL/prerm" || true)"
	printf '  prerm 包内权限（期望 0755）  : %s\n' \
		"$(printf '%s\n' "$TARLIST" | grep 'prerm$' | awk '{print $1}')"
else
	echo "  缺少 DEBIAN/prerm（可选）"
fi
rm -rf "$CTRL"

echo "=== 数据目录由 postinst 创建（deb 里不该带 /Applications/MorningHubIOS6.app 实体）==="
if [ -d "$T/Applications/MorningHubIOS6.app" ]; then
	echo "  警告：deb 里仍有 /Applications 实体目录，会占系统分区" >&2
else
	echo "  OK：/Applications 下没有实体，只有 postinst 建的软链"
fi

echo "=== deb compression (expect data compression gz) ==="
file "$DEB"

echo "=== 二进制体积 ==="
ls -l "$BIN" | awk '{printf "  %s  %.1f KB\n", $9, $5/1024}'
du -sh "$APP" | awk '{print "  app bundle: " $1}'

rm -rf "$T"
