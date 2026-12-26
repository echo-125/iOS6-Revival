#!/usr/bin/env bash
# Five mandatory iOS 6 gates + RetroRadio extra gates, checked on binary inside newest .deb.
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

DEB=$(ls -t "$R"/packages/com.example.retroradio_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "FATAL: no com.example.retroradio_*.deb; run build.sh first" >&2; exit 2; }
echo "=== deb: $DEB ==="
ls -lh "$DEB"

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX") || exit 2
trap 'rm -rf "$T"' EXIT
dpkg-deb -x "$DEB" "$T" || { echo "FATAL: cannot extract deb" >&2; exit 2; }
dpkg-deb -e "$DEB" "$T/DEBIAN" || { echo "FATAL: cannot extract control scripts" >&2; exit 2; }

APP="$T/var/mobile/LegacyApps/RetroRadio.app"
[ -d "$APP" ] || { echo "FATAL: missing var/mobile/LegacyApps/RetroRadio.app in deb" >&2; exit 2; }
BIN="$APP/RetroRadio"
PLIST="$APP/Info.plist"
[ -f "$BIN" ] || { echo "FATAL: missing executable $BIN" >&2; exit 2; }

echo
echo "=== GATE 1/5: Mach-O ARM V7 EXECUTE PIE ==="
HDR_ALL=$($OTOOL -hv "$BIN")
echo "$HDR_ALL" | sed 's/^/  /'
ARCH_LINES=$(echo "$HDR_ALL" | grep -E 'EXECUTE' || true)
ARCH_OK=1
[ -n "$ARCH_LINES" ] || ARCH_OK=0
while IFS= read -r aarch; do
    [ -z "$aarch" ] && continue
    echo "$aarch" | grep -qE 'ARM +V7' || ARCH_OK=0
    echo "$aarch" | grep -q 'EXECUTE' || ARCH_OK=0
    echo "$aarch" | grep -q 'PIE' || ARCH_OK=0
done <<< "$ARCH_LINES"
if [ "$ARCH_OK" -eq 1 ]; then
    echo "  PASS (ARM V7 EXECUTE PIE)"
else
    fail_check "Mach-O header is not ARM V7 EXECUTE PIE"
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
echo "=== GATE 4/5: forbidden iOS 7+ & OpenGL ES symbols (18 total) ==="
FORBIDDEN_FAIL=0
FORBIDDEN_SYMS=(
    NSURLSession
    MPRemoteCommandCenter
    UIVisualEffectView
    NSLayoutConstraint
    CIQRCodeGenerator
    UIAlertController
    WKWebView
    preferredStatusBarStyle
    prefersStatusBarHidden
    UIViewPropertyAnimator
    preferredFramesPerSecond
    usingSpringWithDamping
    firstObject
    "scheduledTimerWithTimeInterval:repeats:block:"
    "timerWithTimeInterval:repeats:block:"
    OpenGLES
    EAGLContext
    CAEAGLLayer
)
for sym in "${FORBIDDEN_SYMS[@]}"; do
    CO=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
    CS=$($STRINGS -a "$BIN" 2>/dev/null | grep -c "$sym" || true)
    CN=$($NM -u "$BIN" 2>/dev/null | grep -c "$sym" || true)
    TOTAL=$((CO + CS + CN))
    printf '  %-46s otool=%s strings=%s nm=%s\n' "$sym" "$CO" "$CS" "$CN"
    if [ "$TOTAL" -ne 0 ]; then
        fail_check "forbidden symbol present: $sym"
        FORBIDDEN_FAIL=1
    fi
done
[ "$FORBIDDEN_FAIL" -eq 0 ] && echo "  PASS (18/18 forbidden symbols clean)" || true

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
echo "=== EXTRA: control.tar.gz maintainer script modes ==="
ar p "$DEB" control.tar.gz | tar -tzv 2>/dev/null | sed 's/^/  /'
for s in postinst postrm; do
    mode=$(ar p "$DEB" control.tar.gz | tar -tzv 2>/dev/null | awk -v name="./$s" -v name2="$s" '$6==name || $6==name2 {print $1}')
    if [ -n "$mode" ]; then
        case "$mode" in
            -rwxr-xr-x) echo "  PASS ($s mode $mode)" ;;
            *) fail_check "$s bad mode: $mode" ;;
        esac
    fi
done

echo
echo "=== EXTRA: data-partition install layout ==="
if [ -e "$T/Applications/RetroRadio.app" ]; then
    fail_check "deb stages real app under /Applications"
else
    echo "  PASS (no real app under /Applications)"
fi
POSTINST="$T/DEBIAN/postinst"
if [ -f "$POSTINST" ] && grep -q "LegacyApps" "$POSTINST" && grep -q "ln -sfn" "$POSTINST"; then
    echo "  PASS (postinst symlinks /Applications/RetroRadio.app -> /var/mobile/LegacyApps/RetroRadio.app)"
else
    fail_check "postinst missing LegacyApps symlink"
fi

echo
echo "=== EXTRA: Info.plist identity ==="
BUNDLE_ID=$(xmllint --xpath "string(//key[text()='CFBundleIdentifier']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
EXECUTABLE=$(xmllint --xpath "string(//key[text()='CFBundleExecutable']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
MIN_OS=$(xmllint --xpath "string(//key[text()='MinimumOSVersion']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
SCHEME=$(xmllint --xpath "string(//key[text()='CFBundleURLSchemes']/following-sibling::array/string[1])" "$PLIST" 2>/dev/null)
SHORT_VER=$(xmllint --xpath "string(//key[text()='CFBundleShortVersionString']/following-sibling::string[1])" "$PLIST" 2>/dev/null)
CTRL_VER=$(awk -F': ' '/^Version:/{print $2}' "$T/DEBIAN/control")
echo "  CFBundleIdentifier=$BUNDLE_ID"
echo "  CFBundleExecutable=$EXECUTABLE"
echo "  MinimumOSVersion=$MIN_OS"
echo "  URL scheme=$SCHEME"
echo "  Info.plist version=$SHORT_VER / control version=$CTRL_VER"
[ "$BUNDLE_ID" = "com.example.retroradio" ] || fail_check "bundle id mismatch"
[ "$EXECUTABLE" = "RetroRadio" ] || fail_check "executable mismatch"
[ "$MIN_OS" = "6.0" ] || fail_check "MinimumOSVersion != 6.0"
[ "$SCHEME" = "retroradio" ] || fail_check "URL scheme != retroradio"
[ "$SHORT_VER" = "$CTRL_VER" ] || fail_check "version mismatch between Info.plist and control"
grep -q "UIBackgroundModes" "$PLIST" && grep -q "<string>audio</string>" "$PLIST" \
    && echo "  PASS (UIBackgroundModes=audio present)" \
    || fail_check "UIBackgroundModes=audio missing"

# Prevent UIPrerenderedIcon=true on iOS 6 (breaks SpringBoard rounded mask)
if grep -q "UIPrerenderedIcon" "$PLIST"; then
    fail_check "UIPrerenderedIcon present in Info.plist (breaks iOS 6 rounded icon mask)"
else
    echo "  PASS (no UIPrerenderedIcon)"
fi

if [ -f "$R/Makefile" ] && grep -q "LegacyNetworkKit.mk" "$R/Makefile"; then
    echo
    echo "=== EXTRA: LegacyNetworkKit static linkage & ca-bundle.crt ==="
    if [ -s "$APP/ca-bundle.crt" ]; then
        echo "  PASS (ca-bundle.crt $(wc -c < "$APP/ca-bundle.crt") bytes)"
    else
        fail_check "ca-bundle.crt missing or empty"
    fi
    DL=$($OTOOL -L "$BIN" 2>/dev/null || true)
    STATIC_OK=1
    for lib in libcurl libssl libcrypto; do
        if echo "$DL" | grep -q "$lib"; then
            echo "  dynamic dependency: $lib"
            STATIC_OK=0
        fi
    done
    if [ "$STATIC_OK" -eq 1 ] && $STRINGS -a "$BIN" 2>/dev/null | grep -q 'LNKClient'; then
        echo "  PASS (static LNK linkage OK, no dynamic libcurl/libssl/libcrypto)"
    else
        fail_check "LNK static linkage check failed"
    fi
    if grep -q -- '-DRR_ENABLE_LNK=1' "$R/Makefile"; then
        echo "  PASS (-DRR_ENABLE_LNK=1 enabled in Makefile)"
    else
        fail_check "-DRR_ENABLE_LNK=1 missing from Makefile"
    fi
fi

# Autotest build mode check
if [ -f "$R/.theos/last_build_mode" ]; then
    MODE=$(cat "$R/.theos/last_build_mode")
    AT_CNT=$($STRINGS -a "$BIN" 2>/dev/null | grep -c 'RRAutotestRunner' || true)
    echo
    echo "=== EXTRA: build mode check (ENABLE_AUTOTEST=$MODE) ==="
    echo "  RRAutotestRunner strings=$AT_CNT"
    if [ "$MODE" = "0" ] && [ "$AT_CNT" -ne 0 ]; then
        fail_check "release build still contains RRAutotestRunner"
    elif [ "$MODE" = "1" ] && [ "$AT_CNT" -eq 0 ]; then
        fail_check "autotest build missing RRAutotestRunner"
    else
        echo "  PASS"
    fi
fi

# Optional icon check (mandatory when icons exist or CHECK_ICONS=1)
if [ "${CHECK_ICONS:-0}" = "1" ] || [ -f "$APP/Icon.png" ]; then
    echo
    echo "=== EXTRA: app icon PNG dimensions ==="
    python3 - "$APP" <<'PY' || fail_check "icon dimension check failed"
import struct, sys, os
app = sys.argv[1]
expected = {
    "Icon.png": (57, 57),
    "Icon@2x.png": (114, 114),
    "Icon-Small.png": (29, 29),
    "Icon-Small@2x.png": (58, 58),
}
ok = True
for name, (ew, eh) in expected.items():
    p = os.path.join(app, name)
    if not os.path.isfile(p):
        print(f"  MISS {name}")
        ok = False
        continue
    with open(p, "rb") as f:
        hdr = f.read(24)
    if hdr[:8] != b"\x89PNG\r\n\x1a\n" or hdr[12:16] != b"IHDR":
        print(f"  BAD PNG {name}")
        ok = False
        continue
    w, h = struct.unpack(">II", hdr[16:24])
    print(f"  {name}: {w}x{h} (expected {ew}x{eh})")
    if (w, h) != (ew, eh):
        ok = False
if not ok:
    sys.exit(1)
PY
    [ "$FAILED" -eq 0 ] && echo "  PASS" || true
fi

# Check shell script LF endings
echo
echo "=== EXTRA: unified catalogs, map assets & node probe ==="
for res in catalog_cn.json world_stations.json map_china_base@2x.png map_china.json map_world_base@2x.png map_world.json tick.wav; do
    if [ -s "$APP/$res" ]; then
        echo "  PASS ($res $(wc -c < "$APP/$res") bytes)"
    else
        fail_check "$res missing or empty"
    fi
done
if [ -e "$APP/chinese_catalog.json" ]; then
    fail_check "deprecated chinese_catalog.json still bundled"
else
    echo "  PASS (deprecated chinese_catalog.json removed)"
fi
if $STRINGS -a "$BIN" 2>/dev/null | grep -q "RRNodeProbeViewController"; then
    echo "  PASS (node probe UI linked)"
else
    fail_check "node probe UI missing"
fi

echo
echo
echo
echo "=== EXTRA: landscape receiver & strict orientation isolation ==="
if $STRINGS -a "$BIN" 2>/dev/null | grep -q "RRLandscapeRadioViewController"; then
    echo "  PASS (RRLandscapeRadioViewController linked)"
else
    fail_check "landscape receiver UI missing"
fi
if $STRINGS -a "$BIN" 2>/dev/null | grep -q "RRLandscapeSkinRenderer"; then
    echo "  PASS (RRLandscapeSkinRenderer linked)"
else
    fail_check "landscape skin renderer missing"
fi
if grep -q "UIInterfaceOrientationPortrait" "$PLIST" && grep -q "UIInterfaceOrientationLandscapeLeft" "$PLIST" && grep -q "UIInterfaceOrientationLandscapeRight" "$PLIST"; then
    echo "  PASS (portrait + landscape Left/Right declared in Info.plist)"
else
    fail_check "Info.plist orientations missing portrait/landscape"
fi

echo "=== EXTRA: LF line endings ==="
CRLF_FILES=$(grep -rl $'\r' "$R/scripts" "$R/layout" 2>/dev/null || true)
if [ -n "$CRLF_FILES" ]; then
    echo "  CRLF found in: $CRLF_FILES" >&2
    fail_check "CRLF line endings in scripts/layout"
else
    echo "  PASS (all scripts and layout files are LF)"
fi
if [ "$FAILED" -eq 0 ]; then
    echo "=== ALL VERIFY GATES PASSED ==="
    exit 0
else
    echo "=== VERIFY FAILED ===" >&2
    exit 1
fi
