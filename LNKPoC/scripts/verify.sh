#!/bin/bash
# Static gate: architecture, min version, signature, package format,
# and the iOS 7+ symbols that must not appear.
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"

for t in "$OTOOL" "$LDID"; do
	[ -x "$t" ] || { echo "缺少 $t" >&2; exit 1; }
done

DEB=$(ls -t "$R"/packages/*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "没有 .deb，先 make package" >&2; exit 1; }
echo "=== deb: $(basename "$DEB") ($(stat -c %s "$DEB") bytes) ==="

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX")
dpkg-deb -x "$DEB" "$T"

# The binary is the file whose name equals the .app directory name.
# Do not use -perm -u+x: DrvFS reports 0777 for every extracted file.
APP=$(find "$T/Applications" -maxdepth 1 -name '*.app' | head -1)
BIN="$APP/$(basename "$APP" .app)"
PLIST="$APP/Info.plist"

echo "=== mach-o header (expect ARM V7 EXECUTE PIE) ==="
$OTOOL -hv "$BIN" | tail -1

echo "=== LC_VERSION_MIN (expect version 6.0 / sdk 6.1) ==="
$OTOOL -l "$BIN" | grep -A 4 LC_VERSION_MIN

echo "=== signature (expect Hash choices=sha1) ==="
$LDID -h "$BIN" 2>&1 | grep -E 'Hash type|Hash choices'

echo "=== forbidden iOS 7+ symbols (expect all 0) ==="
FAIL=0
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController __builtin_available; do
	n=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-26s %s\n' "$sym" "$n"
	[ "$n" -eq 0 ] || FAIL=1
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

echo
if [ "$FAIL" -eq 0 ]; then
	echo "verify: OK"
else
	echo "verify: FORBIDDEN SYMBOLS PRESENT" >&2
	exit 1
fi
