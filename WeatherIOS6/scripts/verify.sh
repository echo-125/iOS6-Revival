#!/bin/bash
# 静态门禁：架构、最低版本、签名、包格式、iOS 7+ 符号。
# 五项必须全绿：ARM V7 EXECUTE PIE / version 6.0 sdk 6.1 / Hash choices=sha1 /
#               禁用符号全 0 / data compression gz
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
APP=$(find "$T/Applications" -maxdepth 1 -name '*.app' | head -1)
[ -n "$APP" ] || { echo "deb 里没有 Applications/*.app" >&2; rm -rf "$T"; exit 1; }
BIN="$APP/$(basename "$APP" .app)"
PLIST="$APP/Info.plist"
[ -f "$BIN" ] || { echo "找不到可执行文件 $BIN" >&2; rm -rf "$T"; exit 1; }

echo "=== mach-o header (expect ARM V7 EXECUTE PIE) ==="
$OTOOL -hv "$BIN" | tail -1

echo "=== LC_VERSION_MIN (expect version 6.0 / sdk 6.1) ==="
$OTOOL -l "$BIN" | grep -A 4 LC_VERSION_MIN

echo "=== signature (expect Hash choices=sha1) ==="
$LDID -h "$BIN" 2>&1 | grep -E 'Hash type|Hash choices|CDHash='

echo "=== forbidden iOS 7+ symbols (expect all 0) ==="
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController WKWebView UIViewPropertyAnimator usingSpringWithDamping preferredStatusBarStyle; do
	printf '  %-24s %s\n' "$sym" "$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)"
done

echo "=== Info.plist ==="
for key in CFBundleIdentifier CFBundleExecutable MinimumOSVersion; do
	printf '%s = ' "$key"
	xmllint --xpath "string(//key[text()='$key']/following-sibling::string[1])" "$PLIST" 2>&1
	echo
done

echo "=== deb compression (expect data compression gz) ==="
file "$DEB"

rm -rf "$T"
