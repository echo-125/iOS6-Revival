#!/bin/bash
# Hard gate. Every check below is fatal: any failure exits non-zero.
# Usage: verify.sh [release|p2-0|p2]
#   release  - product-only assertions (default)
#   p2-0     - additionally require the P2-0 evidence archive (vector/path gates)
#   p2       - additionally require tls-netease.txt (final P2 gate)
set -u
MODE="${1:-release}"
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-/root/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
STRINGS="$TC/strings"
NM="$TC/nm"
fail=0
die() { echo "FAIL: $*" >&2; fail=1; }

for t in "$OTOOL" "$LDID" "$STRINGS" "$NM"; do
	[ -x "$t" ] || { echo "FATAL: missing tool $t" >&2; exit 2; }
done

DEB=$(ls -t "$R"/packages/com.lumone.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "FATAL: no com.lumone.ios6_*.deb (run build.sh first)" >&2; exit 2; }
echo "=== deb: $DEB ==="

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX") || exit 2
dpkg-deb -x "$DEB" "$T" || { echo "FATAL: cannot extract deb" >&2; exit 2; }

APP=$(find "$T/var/mobile/LegacyApps" -maxdepth 1 -name '*.app' 2>/dev/null | head -1)
[ -n "$APP" ] || APP=$(find "$T/Applications" -maxdepth 1 -name '*.app' 2>/dev/null | head -1)
[ -n "$APP" ] || { echo "FATAL: no .app in deb" >&2; rm -rf "$T"; exit 2; }
BIN="$APP/$(basename "$APP" .app)"
PLIST="$APP/Info.plist"
[ -f "$BIN" ] || { echo "FATAL: no executable $BIN" >&2; rm -rf "$T"; exit 2; }

echo "--- install path (expect /var/mobile/LegacyApps) ---"
case "$APP" in
	"$T/var/mobile/LegacyApps/"*) echo "  PASS data-partition install: $APP" ;;
	*) die "app not under /var/mobile/LegacyApps: $APP" ;;
esac

echo "--- mach-o (expect ARM V7 EXECUTE PIE) ---"
HDR=$($OTOOL -hv "$BIN" | tail -1)
echo "  $HDR"
echo "$HDR" | grep -qE "ARM +V7" || die "not ARM V7"
echo "$HDR" | grep -q "EXECUTE" || die "not EXECUTE"
echo "$HDR" | grep -q "PIE" || die "not PIE"

echo "--- LC_VERSION_MIN (expect version 6.0) ---"
VERS=$($OTOOL -l "$BIN" | grep -A4 LC_VERSION_MIN | grep "version" | head -1)
echo "  $VERS"
echo "$VERS" | grep -q "version 6.0" || die "min version not 6.0"

echo "--- signature (expect sha1) ---"
SIG=$($LDID -h "$BIN" 2>&1 | grep -E 'Hash choices' || true)
echo "  $SIG"
echo "$SIG" | grep -q "sha1" || die "signature is not sha1"

echo "--- forbidden iOS 7+ symbols (expect 0): otool + strings + nm ---"
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController; do
	co=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	cs=$($STRINGS -a "$BIN" 2>/dev/null | grep -c "$sym" || true)
	cn=$($NM -u "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s otool=%s strings=%s nm=%s\n' "$sym" "$co" "$cs" "$cn"
	[ "$co" -eq 0 ] || die "forbidden symbol present: $sym (otool=$co)"
	[ "$cs" -eq 0 ] || die "forbidden symbol present: $sym (strings=$cs)"
	[ "$cn" -eq 0 ] || die "forbidden symbol present: $sym (nm=$cn)"
done

echo "--- no dynamic libcurl/libssl/libcrypto ---"
DL=$($OTOOL -L "$BIN" 2>/dev/null || true)
for lib in libcurl libssl libcrypto; do
	if echo "$DL" | grep -q "$lib"; then
		echo "$DL" | grep "$lib"
		die "dynamic dependency on $lib"
	fi
done
echo "  none"

echo "--- ca-bundle present in app ---"
[ -f "$APP/ca-bundle.crt" ] || die "ca-bundle.crt missing from .app"
[ -s "$APP/ca-bundle.crt" ] || die "ca-bundle.crt is empty"

echo "--- Info.plist identity ---"
ID=$(grep -A1 '<key>CFBundleIdentifier</key>' "$PLIST" | grep -o 'com\.lumone\.ios6' | head -1)
[ "$ID" = "com.lumone.ios6" ] || die "bundle id is not com.lumone.ios6"
grep -q '<string>6.0</string>' "$PLIST" || die "MinimumOSVersion not 6.0"
grep -q '<string>lmone</string>' "$PLIST" || die "URL scheme lmone missing"
grep -q '<string>Lumone</string>' "$PLIST" || die "display name Lumone missing"
grep -q '<string>2.0.0</string>' "$PLIST" || die "CFBundleShortVersionString not 2.0.0"

echo "--- session path single source (expect under Application Support/lumone/) ---"
SP="$R/Sources/Storage/LMStoragePaths.m"
SS="$R/Sources/Storage/LMSessionStore.m"
[ -f "$SP" ] && [ -f "$SS" ] || die "storage sources missing"
grep -q 'stringByAppendingPathComponent:@"lumone_session.json"' "$SP" \
	|| die "LMStoragePaths missing session filename"
grep -q 'sessionFilePath' "$SS" || die "LMSessionStore not using LMStoragePaths.sessionFilePath"
if grep -q 'buildSessionPath' "$SS"; then die "LMSessionStore still builds its own session path"; fi
if grep -q 'Application Support' "$SS"; then die "LMSessionStore hardcodes Application Support"; fi
echo "  single source OK"

echo "--- proxy binds loopback only (S2: no INADDR_ANY) ---"
if grep -rIn 'INADDR_ANY' "$R/Sources/Media" 2>/dev/null | grep -q .; then
	grep -rIn 'INADDR_ANY' "$R/Sources/Media" >&2
	die "INADDR_ANY found in media sources (must bind 127.0.0.1 only)"
else
	echo "  none"
fi

echo "--- no 'kumone' string in project sources/scripts ---"
# verify.sh / evidence tooling legitimately reference both package names; the
# gate targets app source and packaging only.
HITS=$(grep -rIl "kumone" "$R/Sources" "$R/Makefile" "$R/control" "$R/scripts" "$R/layout" 2>/dev/null \
	| grep -v -E 'verify\.sh|p2_evidence\.sh|redact_log\.py' || true)
if [ -n "$HITS" ]; then
	echo "$HITS"
	die "found 'kumone' string in project sources"
else
	echo "  none"
fi

echo "--- release test symbols stripped (expect 0) ---"
CNT=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "LMAutotest" || true)
printf '  LMAutotest symbols: %s\n' "$CNT"
[ "$CNT" -eq 0 ] || die "LMAutotest not stripped in release build"

echo "--- deb compression (expect control.tar.gz + data.tar.gz) ---"
COMP=$(ar t "$DEB" 2>/dev/null | tr '\n' ' ' || true)
echo "  members: $COMP"
echo "$COMP" | grep -q "control.tar.gz" || die "control.tar is not gz"
echo "$COMP" | grep -q "data.tar.gz" || die "data.tar is not gz"

echo "--- evidence/p2 archive (mode: $MODE) ---"
E="$R/evidence/p2"
if [ "$MODE" = "p2-0" ] || [ "$MODE" = "p2" ]; then
	for f in dpkg-l.txt sha256.txt autotest.log; do
		[ -s "$E/$f" ] || die "evidence/p2/$f missing or empty"
	done
	grep -q 'PASS crypto_eapi_vector' "$E/autotest.log" || die "autotest: crypto_eapi_vector not PASS"
	grep -q 'PASS session_path_under_lumone_dir' "$E/autotest.log" || die "autotest: session path gate not PASS"
	grep -q 'failures=0' "$E/autotest.log" || die "autotest: failures != 0"
	echo "  evidence OK"
fi
if [ "$MODE" = "p2" ]; then
	[ -s "$E/tls-netease.txt" ] || die "evidence/p2/tls-netease.txt missing"
	echo "  tls evidence OK"
fi
if [ "$MODE" = "p3" ]; then
	E3="$R/evidence/p3"
	for f in autotest.log longtest.log dpkg-l.txt sha256.txt df.txt; do
		[ -s "$E3/$f" ] || die "evidence/p3/$f missing or empty"
	done
	grep -q 'failures=0' "$E3/autotest.log" || die "p3 autotest failures != 0"
	grep -q 'failures=0' "$E3/longtest.log" || die "p3 longtest failures != 0"
	$STRINGS -a "$BIN" 2>/dev/null | grep -q 'LMAudioProxy' || die "LMAudioProxy not present in binary"
	$STRINGS -a "$BIN" 2>/dev/null | grep -q 'LMMediaEngine' || die "LMMediaEngine not present in binary"
	echo "  p3 evidence/symbols OK"
fi

rm -rf "$T"
if [ "$fail" -ne 0 ]; then
	echo "=== VERIFY FAILED ==="
	exit 1
fi
echo "=== VERIFY PASSED ==="
exit 0
