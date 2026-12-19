#!/bin/bash
# Five fatal iOS 6 gates, checked against the binary inside the newest .deb.
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
STRINGS="$TC/strings"
NM="$TC/nm"
FAILED=0

fail_check() {
    echo "  FAIL: $*" >&2
    FAILED=1
}

for tool in "$OTOOL" "$LDID" "$STRINGS" "$NM"; do
    [ -x "$tool" ] || { echo "FATAL: missing tool $tool" >&2; exit 2; }
done
for tool in dpkg-deb ar file xmllint; do
    command -v "$tool" >/dev/null 2>&1 || { echo "FATAL: missing host tool $tool" >&2; exit 2; }
done

DEB=$(ls -t "$R"/packages/com.piliplus.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "FATAL: no com.piliplus.ios6_*.deb; run build.sh first" >&2; exit 2; }
echo "=== deb: $DEB ==="

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX") || exit 2
trap 'rm -rf "$T"' EXIT
dpkg-deb -x "$DEB" "$T" || { echo "FATAL: cannot extract deb" >&2; exit 2; }
dpkg-deb -e "$DEB" "$T/DEBIAN" || { echo "FATAL: cannot extract control scripts" >&2; exit 2; }

APP="$T/var/mobile/LegacyApps/PiliPlusIOS6.app"
[ -d "$APP" ] || { echo "FATAL: no var/mobile/LegacyApps/PiliPlusIOS6.app in deb" >&2; exit 2; }
BIN="$APP/PiliPlusIOS6"
PLIST="$APP/Info.plist"
[ -f "$BIN" ] || { echo "FATAL: missing executable $BIN" >&2; exit 2; }

echo
echo "=== EXTRA: v1.4.3 data-partition install layout ==="
if [ -e "$T/Applications/PiliPlusIOS6.app" ]; then
    fail_check "deb still stages a real PiliPlusIOS6.app under /Applications (iOS 6 will skip the rounded icon mask)"
else
    echo "  PASS (no real app under Applications)"
fi
POSTINST="$T/DEBIAN/postinst"
if [ -f "$POSTINST" ] && grep -q "LegacyApps" "$POSTINST" && grep -q "ln -sfn" "$POSTINST"; then
    echo "  PASS (postinst symlinks /Applications/PiliPlusIOS6.app to /var/mobile/LegacyApps/PiliPlusIOS6.app)"
else
    fail_check "postinst missing /Applications -> /var/mobile/LegacyApps symlink"
fi

echo
echo "=== GATE 1/5: Mach-O ARM V7 EXECUTE PIE ==="
HDR_ALL=$($OTOOL -hv "$BIN")
echo "$HDR_ALL" | sed 's/^/  /'
ARCH_LINES=$(echo "$HDR_ALL" | grep -E 'EXECUTE' || true)
ARCH_OK=1
if [ -z "$ARCH_LINES" ]; then ARCH_OK=0; fi
while IFS= read -r aarch; do
    [ -z "$aarch" ] && continue
    echo "$aarch" | grep -qE 'ARM +V7' || ARCH_OK=0
    echo "$aarch" | grep -q 'EXECUTE' || ARCH_OK=0
    echo "$aarch" | grep -q 'PIE' || ARCH_OK=0
done <<< "$ARCH_LINES"
if [ "$ARCH_OK" -eq 1 ]; then
    echo "  PASS (all arch slices: ARM V7 EXECUTE PIE)"
else
    fail_check "Mach-O header is not all-slices ARM V7 EXECUTE PIE"
fi

echo
echo "=== GATE 2/5: LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1 ==="
VERSION_INFO=$($OTOOL -l "$BIN" | grep -A 4 'LC_VERSION_MIN_IPHONEOS')
echo "$VERSION_INFO" | sed 's/^/  /'
if echo "$VERSION_INFO" | grep -q 'version 6.0' && echo "$VERSION_INFO" | grep -q 'sdk 6.1'; then
    echo "  PASS"
else
    fail_check "LC_VERSION_MIN_IPHONEOS is not version 6.0 / sdk 6.1"
fi

echo
echo "=== GATE 3/5: code signature Hash choices=sha1 ==="
SIG=$($LDID -h "$BIN" 2>&1 | grep -E 'Hash type|Hash choices|CDHash=' || true)
echo "$SIG" | sed 's/^/  /'
if echo "$SIG" | grep -q 'Hash choices=sha1'; then
    echo "  PASS"
else
    fail_check "signature is not sha1"
fi

echo
echo "=== GATE 4/5: forbidden iOS 7+ symbols ==="
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController WKWebView NSProgress UIBlurEffect UISearchController AVPlayerViewController prefersStatusBarHidden NSURLQueryItem UITraitCollection; do
    CO=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
    CS=$($STRINGS -a "$BIN" 2>/dev/null | grep -c "$sym" || true)
    CN=$($NM -u "$BIN" 2>/dev/null | grep -c "$sym" || true)
    TOTAL=$((CO + CS + CN))
    printf '  %-24s otool=%s strings=%s nm=%s\n' "$sym" "$CO" "$CS" "$CN"
    [ "$TOTAL" -eq 0 ] || fail_check "forbidden symbol present: $sym"
done
[ "$FAILED" -eq 0 ] && echo "  PASS" || true

echo
echo "=== GATE 5/5: Debian package gzip compression ==="
MEMBERS=$(ar t "$DEB" 2>/dev/null || true)
echo "  members: $(echo "$MEMBERS" | tr '\n' ' ')"
file "$DEB" | sed 's/^/  /'
if echo "$MEMBERS" | grep -q 'control.tar.gz' && echo "$MEMBERS" | grep -q 'data.tar.gz'; then
    echo "  PASS"
else
    fail_check ".deb is not gzip-compressed"
fi

echo
echo "=== EXTRA: ca-bundle.crt inside .app ==="
if [ -s "$APP/ca-bundle.crt" ]; then
    echo "  PASS ($(wc -c < "$APP/ca-bundle.crt") bytes)"
else
    fail_check "ca-bundle.crt missing or empty in .app"
fi

echo
echo "=== EXTRA: player icon resources inside .app ==="
PLAYER_ICON_FAIL=0
for icon in player_play_white.png player_play_white@2x.png player_pause_white.png player_fullscreen_white.png player_fullscreen_exit_white.png player_replay_white.png player_check_pink.png player_image_broken_white.png player_image_placeholder.png player_image_placeholder@2x.png player_image_broken_dark.png player_image_broken_dark@2x.png player_scrim_top.png player_scrim_top@2x.png player_scrim_bottom.png player_scrim_bottom@2x.png tab_selection.png tab_selection@2x.png; do
    if [ ! -s "$APP/$icon" ]; then echo "  MISS $icon"; PLAYER_ICON_FAIL=1; fi
done
if [ "$PLAYER_ICON_FAIL" -eq 0 ]; then
    echo "  PASS (player icons + scrims + placeholder/broken + tab selection bundled)"
else
    fail_check "player icon resources missing in .app"
fi

echo "=== EXTRA: static LegacyNetworkKit linkage ==="
DL=$($OTOOL -L "$BIN" 2>/dev/null || true)
STATIC_OK=1
for lib in libcurl libssl libcrypto; do
    if echo "$DL" | grep -q "$lib"; then
        echo "  dynamic dependency: $lib"
        STATIC_OK=0
    fi
done
if [ "$STATIC_OK" -eq 1 ] && $STRINGS -a "$BIN" 2>/dev/null | grep -q 'LNKClient'; then
    echo "  PASS (no dynamic libcurl/libssl/libcrypto; LNKClient symbol present)"
else
    fail_check "LegacyNetworkKit static linkage check failed"
fi

echo
echo "=== EXTRA: v1.3.x search UI bitmap resources inside .app ==="
SEARCH_ASSET_FAIL=0
for base in search_bar_bg search_field_bg search_tag_bg search_discover_bg search_discover_bg_hl search_badge_hot search_badge_new search_badge_top search_entry_bg search_entry_bg_hl search_refresh search_icon; do
    for suffix in "" "@2x"; do
        if [ ! -s "$APP/${base}${suffix}.png" ]; then echo "  MISS ${base}${suffix}.png"; SEARCH_ASSET_FAIL=1; fi
    done
done
if [ "$SEARCH_ASSET_FAIL" -eq 0 ]; then
    echo "  PASS (12 pre-rendered search assets @1x + @2x bundled)"
else
    fail_check "search UI bitmap resources missing in .app"
fi

echo
echo "=== EXTRA: v1.4.0 live UI bitmap resources inside .app ==="
LIVE_ASSET_FAIL=0
for base in live_tag_bg live_tag_bg_sel live_area_pill live_area_nav_sel; do
    for suffix in "" "@2x"; do
        if [ ! -s "$APP/${base}${suffix}.png" ]; then echo "  MISS ${base}${suffix}.png"; LIVE_ASSET_FAIL=1; fi
    done
done
if [ "$LIVE_ASSET_FAIL" -eq 0 ]; then
    echo "  PASS (4 pre-rendered live UI assets @1x + @2x bundled)"
else
    fail_check "live UI bitmap resources missing in .app"
fi

echo
echo "=== EXTRA: Info.plist identity and icons ==="
BUNDLE_ID=$(xmllint --xpath "string(//key[text()='CFBundleIdentifier']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
EXECUTABLE=$(xmllint --xpath "string(//key[text()='CFBundleExecutable']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
MIN_OS=$(xmllint --xpath "string(//key[text()='MinimumOSVersion']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
SCHEME=$(xmllint --xpath "string(//key[text()='CFBundleURLSchemes']/following-sibling::array/string[1])" "$PLIST" 2>/dev/null)
echo "  CFBundleIdentifier=$BUNDLE_ID"
echo "  CFBundleExecutable=$EXECUTABLE"
echo "  MinimumOSVersion=$MIN_OS"
echo "  URL scheme=$SCHEME"
[ "$BUNDLE_ID" = "com.piliplus.ios6" ] || fail_check "bundle id mismatch"
[ "$EXECUTABLE" = "PiliPlusIOS6" ] || fail_check "executable name mismatch"
[ "$MIN_OS" = "6.0" ] || fail_check "MinimumOSVersion is not 6.0"
[ "$SCHEME" = "piliplus" ] || fail_check "URL scheme is not piliplus"
for icon in Icon.png Icon@2x.png Icon-Small.png Icon-Small@2x.png; do
    [ -s "$APP/$icon" ] || fail_check "missing icon $icon"
done

echo
echo "=== EXTRA: v1.4.0 app icon pixel-size gate (57/114/29/58) ==="
png_dim() {
    od -An -tu1 -j16 -N8 "$1" | awk '{printf "%dx%d", $1*16777216+$2*65536+$3*256+$4, $5*16777216+$6*65536+$7*256+$8}'
}
ICON_SIZE_FAIL=0
for spec in "Icon.png:57x57" "Icon@2x.png:114x114" "Icon-Small.png:29x29" "Icon-Small@2x.png:58x58"; do
    icon="${spec%%:*}"; want="${spec##*:}"; path="$APP/$icon"
    if [ ! -s "$path" ]; then echo "  MISS $icon"; ICON_SIZE_FAIL=1; fail_check "missing app icon $icon"; continue; fi
    if ! file -b "$path" | grep -q '^PNG image data'; then echo "  $icon is not a PNG"; ICON_SIZE_FAIL=1; fail_check "app icon $icon is not PNG"; continue; fi
    got=$(png_dim "$path")
    printf '  %-20s %s (want %s)\n' "$icon" "$got" "$want"
    [ "$got" = "$want" ] || { ICON_SIZE_FAIL=1; fail_check "app icon $icon is $got, want $want"; }
done
if [ "$ICON_SIZE_FAIL" -eq 0 ]; then echo "  PASS (4 iOS 6 icon sizes exact)"; fi

echo
echo "=== EXTRA: v1.4.3 Info.plist icon declarations / UIPrerenderedIcon absence / CFBundleVersion ==="
PLIST_BUILD=$(xmllint --xpath "string(//key[text()='CFBundleVersion']/following-sibling::string[1])" "$PLIST" 2>/dev/null | tr -d '\r')
PRERENDER_TRUE=$(xmllint --xpath "count(//key[text()='UIPrerenderedIcon']/following-sibling::*[1][self::true])" "$PLIST" 2>/dev/null)
ICONS_KEY=$(xmllint --xpath "count(//key[text()='CFBundleIcons'])" "$PLIST" 2>/dev/null)
echo "  CFBundleVersion=$PLIST_BUILD UIPrerenderedIconTrue=$PRERENDER_TRUE CFBundleIconsKeys=$ICONS_KEY"
[ "$ICONS_KEY" -eq 0 ] || fail_check "CFBundleIcons present; keep CFBundleIconFiles + CFBundleIconFile only (MorningHub/Lumone pattern)"
[ "$PLIST_BUILD" = "12" ] || fail_check "CFBundleVersion is not 12 (got $PLIST_BUILD)"
[ "$PRERENDER_TRUE" -eq 0 ] || fail_check "UIPrerenderedIcon=true disables the iOS 6 rounded icon mask; remove it"
ICON_DECL_FAIL=0
for icon in Icon.png Icon@2x.png Icon-Small.png Icon-Small@2x.png; do
    n=$(xmllint --xpath "count(//key[text()='CFBundleIconFiles']/following-sibling::array[1]/string[text()='$icon'])" "$PLIST" 2>/dev/null)
    echo "  CFBundleIconFiles contains $icon: $n"
    [ "$n" = "1" ] || { ICON_DECL_FAIL=1; fail_check "CFBundleIconFiles missing $icon"; }
done
[ "$ICON_DECL_FAIL" -eq 0 ] && [ "$PRERENDER_TRUE" -eq 0 ] && [ "$ICONS_KEY" -eq 0 ] && echo "  PASS (4 icon files declared + UIPrerenderedIcon/CFBundleIcons absent so SpringBoard masks)"

echo
echo "=== EXTRA: autotest symbol mode ==="
BUILD_MODE=$(cat "$R/.theos/last_build_mode" 2>/dev/null || echo unknown)
AT_SYMBOLS=$($STRINGS -a "$BIN" 2>/dev/null | grep -c 'PPAutotestRunner' || true)
TRIGGER_SYMBOLS=$($STRINGS -a "$BIN" 2>/dev/null | grep -c 'piliplus_autotest.trigger' || true)
echo "  build_mode=$BUILD_MODE PPAutotestRunner=$AT_SYMBOLS trigger=$TRIGGER_SYMBOLS"
if [ "$BUILD_MODE" = "0" ]; then
    [ "$AT_SYMBOLS" -eq 0 ] || fail_check "release build still contains PPAutotestRunner"
    [ "$TRIGGER_SYMBOLS" -eq 0 ] || fail_check "release build still contains autotest trigger literal"
elif [ "$BUILD_MODE" = "1" ]; then
    [ "$AT_SYMBOLS" -gt 0 ] || fail_check "autotest build is missing PPAutotestRunner"
    [ "$TRIGGER_SYMBOLS" -gt 0 ] || fail_check "autotest build is missing trigger literal"
else
    fail_check "unknown build mode marker"
fi

echo
echo
echo "=== EXTRA: control / Info.plist version consistency ==="
CONTROL_VERSION=$(awk -F': ' '/^Version:/{print $2; exit}' "$R/control" | tr -d '\r')
PLIST_VERSION=$(xmllint --xpath "string(//key[text()='CFBundleShortVersionString']/following-sibling::string[1])" "$PLIST" 2>/dev/null | tr -d '\r')
echo "  control Version=$CONTROL_VERSION  Info.plist CFBundleShortVersionString=$PLIST_VERSION"
if [ -n "$CONTROL_VERSION" ] && [ "$CONTROL_VERSION" = "$PLIST_VERSION" ] && [ "$CONTROL_VERSION" = "1.4.3" ]; then
    echo "  PASS"
else
    fail_check "control Version ($CONTROL_VERSION) != Info.plist CFBundleShortVersionString ($PLIST_VERSION)"
fi

if [ "$FAILED" -ne 0 ]; then
    echo "=== VERIFY FAILED ==="
    exit 1
fi
echo "=== VERIFY PASSED: five gates green ==="
exit 0
