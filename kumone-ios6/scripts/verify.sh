#!/bin/bash
# Verify the built binaries: arch, min version, SHA-1 signature, hook dylib,
# resources (48pt badges & alarm_fallback.caf), Info.plist keys, forbidden
# iOS 7+ symbols, UI static rules, and release test-code stripping.
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
for t in "$OTOOL" "$LDID"; do
	[ -x "$t" ] || { echo "缺少 $t" >&2; exit 1; }
done
DEB=$(ls -t "$R"/packages/com.kumone.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "未找到 .deb，请先执行 scripts/build.sh" >&2; exit 1; }

echo "=== deb: $DEB ==="
mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX")
dpkg-deb -x "$DEB" "$T"
BIN="$T/Applications/KumoneIOS6.app/KumoneIOS6"
PLIST="$T/Applications/KumoneIOS6.app/Info.plist"
HOOK="$T/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.dylib"
HOOK_PLIST="$T/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.plist"

echo "=== mach-o header (KumoneIOS6) ==="
$OTOOL -hv "$BIN" | tail -2

echo "=== LC_VERSION_MIN (KumoneIOS6) ==="
$OTOOL -l "$BIN" | grep -A 4 LC_VERSION_MIN

echo "=== signature (KumoneIOS6, expect Hash choices=sha1) ==="
$LDID -h "$BIN" 2>&1 | grep -E 'Hash type|Hash choices|CDHash='

echo "=== SpringBoard hook dylib ==="
ls -l "$HOOK" "$HOOK_PLIST" 2>&1
$OTOOL -hv "$HOOK" | tail -2
$OTOOL -l "$HOOK" | grep -A 4 LC_VERSION_MIN
$LDID -h "$HOOK" 2>&1 | grep -E 'Hash type|Hash choices|CDHash='

echo "=== linked frameworks ==="
$OTOOL -L "$BIN" | grep -E 'framework|libobjc|libSystem'

echo "=== app icons, 48pt grid badges & alarm_fallback.caf ==="
ls -l "$T/Applications/KumoneIOS6.app/Icon"*.png "$T/Applications/KumoneIOS6.app/grid_"*.png "$T/Applications/KumoneIOS6.app/alarm_fallback.caf" 2>&1

echo "=== Info.plist keys ==="
for key in CFBundleIdentifier CFBundleExecutable CFBundleShortVersionString MinimumOSVersion; do
	printf '%s = ' "$key"
	xmllint --xpath "string(//key[text()='$key']/following-sibling::string[1])" "$PLIST" 2>&1
	echo
done
echo "UIBackgroundModes:"
xmllint --xpath '//key[text()="UIBackgroundModes"]/following-sibling::array' "$PLIST" 2>&1
echo
echo "CFBundleURLSchemes:"
xmllint --xpath '//key[text()="CFBundleURLSchemes"]/following-sibling::array' "$PLIST" 2>&1
echo

echo "=== forbidden iOS 7+ symbols (expect all 0) ==="
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController; do
	count=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s %s\n' "$sym" "$count"
done
AVP_VOL_SRC=$(grep -rnE '\bavPlayer\.volume\b|\bfallbackPlayer\.volume\b|AVPlayer.*volume' "$R/Sources" | wc -l)
printf '  %-24s %s\n' "AVPlayer.volume(src)" "$AVP_VOL_SRC"

echo "=== static UI constraint scan ==="
for pat in "heightForRowAtIndexPath:" "masksToBounds" "shadowOpacity"; do
	count=$(grep -rn "$pat" "$R/Sources" | wc -l)
	printf '  %-28s %s\n' "$pat" "$count"
done

echo "=== expected symbols present ==="
for sym in NSURLConnection MPNowPlayingInfoCenter AVAudioSession UILocalNotification UIDatePicker; do
	count=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s %s\n' "$sym" "$count"
done

echo "=== deb compression & control scripts ==="
file "$DEB"
dpkg-deb -I "$DEB"
dpkg-deb --ctrl-tarfile "$DEB" | tar -tvf -

echo "=== release test-code stripping check (KMM3Autotest & armrtc25) ==="
for sym in KMM3Autotest armrtc25; do
	count=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	str_count=$(grep -a -c "$sym" "$BIN" || true)
	printf '  %-24s objc=%s raw=%s\n' "$sym" "$count" "$str_count"
done

rm -rf "$T"
