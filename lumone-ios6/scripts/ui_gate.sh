#!/bin/bash
# Lightweight UI/binary gate for the Obsidian Studio refactor. Works on a raw
# .app directory, so it never requires building a .deb:
#   bash scripts/ui_gate.sh [path/to/LumoneIOS6.app] [log path]
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
STRINGS="$TC/strings"
NM="$TC/nm"

APP="${1:-$R/.theos/obj/debug/armv7/LumoneIOS6.app}"
BIN="$APP/LumoneIOS6"
OUT="${2:-$R/evidence/ui/gate.log}"
mkdir -p "$(dirname "$OUT")"
exec > >(tee "$OUT") 2>&1

fail=0
die() { echo "FAIL: $*" >&2; fail=1; }
pass() { echo "  PASS: $*"; }

for t in "$OTOOL" "$LDID" "$STRINGS" "$NM"; do
	[ -x "$t" ] || { echo "FATAL: missing tool $t" >&2; exit 2; }
done
[ -f "$BIN" ] || { echo "FATAL: no executable $BIN" >&2; exit 2; }
echo "=== app: $APP ==="
echo "=== binary: $(stat -c '%s' "$BIN") bytes ==="

echo "--- mach-o (expect ARM V7 EXECUTE PIE) ---"
HDR=$($OTOOL -hv "$BIN" 2>/dev/null | grep -E 'ARM' | head -1)
echo "  $HDR"
echo "$HDR" | grep -qE "ARM +V7" && pass "ARM V7" || die "not ARM V7"
echo "$HDR" | grep -q "EXECUTE" && pass "EXECUTE" || die "not EXECUTE"
echo "$HDR" | grep -q "PIE" && pass "PIE" || die "not PIE"

echo "--- LC_VERSION_MIN_IPHONEOS (expect 6.0) ---"
VERS=$($OTOOL -l "$BIN" 2>/dev/null | grep -A4 LC_VERSION_MIN_IPHONEOS | grep "version" | head -1)
echo "  $VERS"
echo "$VERS" | grep -q "version 6.0" && pass "min iOS 6.0" || die "min version not 6.0"

echo "--- signature (expect sha1) ---"
SIG=$($LDID -h "$BIN" 2>&1 | grep -E 'Hash choices' | head -1)
echo "  $SIG"
echo "$SIG" | grep -q "sha1" && pass "sha1 signature" || die "signature is not sha1"

echo "--- forbidden iOS 7+ symbols (expect 0) ---"
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController; do
	co=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	cs=$($STRINGS -a "$BIN" 2>/dev/null | grep -c "$sym" || true)
	cn=$($NM -u "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s otool=%s strings=%s nm=%s\n' "$sym" "$co" "$cs" "$cn"
	[ "$co" -eq 0 ] && [ "$cs" -eq 0 ] && [ "$cn" -eq 0 ] || die "forbidden symbol: $sym"
done
pass "iOS 7+ symbols absent"

echo "--- no dynamic libcurl/libssl/libcrypto ---"
DL=$($OTOOL -L "$BIN" 2>/dev/null || true)
for lib in libcurl libssl libcrypto; do
	if echo "$DL" | grep -q "$lib"; then echo "$DL" | grep "$lib"; die "dynamic $lib"; fi
done
echo "$DL" | grep -q "Security.framework" && pass "Security.framework linked" \
	|| die "Security.framework not linked"

echo "--- release test symbols stripped (expect 0) ---"
stripped=0
for sym in LMAutotest LMTestSuite debugForceDailyFailure; do
	CNT=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	SCNT=$($STRINGS -a "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s otool=%s strings=%s\n' "$sym" "$CNT" "$SCNT"
	if [ "$CNT" -ne 0 ] || [ "$SCNT" -ne 0 ]; then stripped=1; fi
done
[ "$stripped" -eq 0 ] && pass "test symbols stripped" || die "test symbols not stripped"

echo "--- scroll path: zero CALayer effects in Sources/UI ---"
BADUI=$(grep -rIn -E 'layer\.cornerRadius|layer\.masksToBounds|shadowOpacity|layer\.borderWidth|masksToBounds' "$R/Sources/UI" 2>/dev/null || true)
if [ -n "$BADUI" ]; then echo "$BADUI" >&2; die "forbidden layer effect in UI"; else pass "no cornerRadius/shadow/masksToBounds"; fi

echo "--- scroll path: zero clearColor backgrounds in Sources/UI ---"
BADCLR=$(grep -rIn -E 'backgroundColor *= *\[UIColor clearColor\]|backgroundColor *= *UIColor\.clearColor' "$R/Sources/UI" 2>/dev/null || true)
if [ -n "$BADCLR" ]; then echo "$BADCLR" >&2; die "clearColor background in UI"; else pass "no clearColor backgrounds"; fi

echo "--- search page uses no UISearchBar ---"
if grep -rIn 'UISearchBar' "$R/Sources/UI" 2>/dev/null | grep -q .; then
	grep -rIn 'UISearchBar' "$R/Sources/UI" >&2; die "UISearchBar still in UI sources"
else
	pass "custom dark search field only"
fi

echo "--- no iOS 6 emoji play glyph / silver UIDatePicker ---"
if grep -rIn '▶ 播放全部' "$R/Sources/UI" 2>/dev/null | grep -q .; then
	die "emoji play glyph still in play-all button"
else
	pass "vector play glyph only"
fi
if grep -rIn 'UIDatePicker' "$R/Sources/UI" 2>/dev/null | grep -q .; then
	die "system UIDatePicker still present"
else
	pass "custom dark clock card only"
fi

echo "--- palette / chrome markers present ---"
for marker in 0x0B0C0F 0xF2B43B 0x15171D 0x12141A 0x38BDF8 SelectionIndicatorImage LMApplyFlatNavBar LMImageToggle; do
	grep -rIq "$marker" "$R/Sources/UI" && pass "$marker" || die "missing $marker"
done

echo "--- isolation: no kumone literal, loopback-only proxy ---"
HITS=$(grep -rIl "kumone" "$R/Sources" 2>/dev/null || true)
if [ -n "$HITS" ]; then echo "$HITS" >&2; die "kumone literal in Sources"; else pass "no kumone literal"; fi
if grep -rIn 'INADDR_ANY' "$R/Sources/Media" 2>/dev/null | grep -q .; then
	die "INADDR_ANY in media sources"
else
	pass "proxy binds loopback only"
fi
if grep -rIn 'AVPlayer\.volume' "$R/Sources" 2>/dev/null | grep -q .; then
	die "AVPlayer.volume used"
else
	pass "AVPlayer.volume unused"
fi

echo "=== RESULT: $([ "$fail" -eq 0 ] && echo PASS || echo FAIL) ==="
exit "$fail"