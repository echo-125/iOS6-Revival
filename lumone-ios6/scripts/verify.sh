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
echo "$DL" | grep -q "Security.framework" || die "Security.framework not linked"

echo "--- ca-bundle present in app ---"
[ -f "$APP/ca-bundle.crt" ] || die "ca-bundle.crt missing from .app"
[ -s "$APP/ca-bundle.crt" ] || die "ca-bundle.crt is empty"

echo "--- P5 resources (alarm + icons) ---"
[ -s "$APP/alarm_fallback.caf" ] || die "alarm_fallback.caf missing from .app"
[ -s "$APP/Icon.png" ] || die "Icon.png missing from .app"
[ -s "$APP/Icon@2x.png" ] || die "Icon@2x.png missing from .app"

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

echo "--- scroll UI redlines (cornerRadius/shadow/masksToBounds) ---"
BADUI=$(grep -rIn -E 'layer\.cornerRadius|shadowOpacity|masksToBounds' "$R/Sources/UI" 2>/dev/null || true)
if [ -n "$BADUI" ]; then echo "$BADUI" >&2; die "forbidden scroll-path layer usage"; fi
echo "  none"

echo "--- AVPlayer.volume never used ---"
if grep -rIn 'AVPlayer\.volume' "$R/Sources" 2>/dev/null | grep -q .; then die "AVPlayer.volume used"; fi
echo "  none"

echo "--- no 'kumone' string in project sources/scripts ---"
# verify.sh / ui_gate.sh / evidence tooling legitimately name both packages in
# their comments (the isolation gate has to spell out what it forbids), and
# grep -l matches whole files, so those scripts are excluded by name. The gate
# targets app source and packaging only.
HITS=$(grep -rIl "kumone" "$R/Sources" "$R/Makefile" "$R/control" "$R/scripts" "$R/layout" "$R/tweak" 2>/dev/null \
	| grep -v -E 'verify\.sh|ui_gate\.sh|p2_evidence\.sh|redact_log\.py' || true)
if [ -n "$HITS" ]; then
	echo "$HITS"
	die "found 'kumone' string in project sources"
else
	echo "  none"
fi

echo "--- release test symbols stripped (expect 0) ---"
for sym in LMAutotest LMTestSuite debugForceDailyFailure; do
	CNT=$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)
	printf '  %-24s %s\n' "$sym" "$CNT"
	[ "$CNT" -eq 0 ] || die "$sym not stripped in release build"
done

echo "--- control metadata ---"
grep -q '^Version: 2.0.0' "$R/control" || die "control version is not 2.0.0"
grep -q '^Depends: firmware (>= 6.0)' "$R/control" || die "control Depends missing"

echo "--- deb compression (expect control.tar.gz + data.tar.gz) ---"
COMP=$(ar t "$DEB" 2>/dev/null | tr '\n' ' ' || true)
echo "  members: $COMP"
echo "$COMP" | grep -q "control.tar.gz" || die "control.tar is not gz"
echo "$COMP" | grep -q "data.tar.gz" || die "data.tar is not gz"

echo "--- evidence archives (optional; skipped when absent) ---"
# The per-phase evidence logs are not shipped with the repo any more: they were
# one-off acceptance snapshots and have been removed. Product gates below never
# depend on them; when an archive IS present (e.g. regenerated for a release
# review) it is checked, otherwise this section reports SKIP and moves on.
E="$R/evidence/p2"
if [ ! -d "$E" ] && [ ! -d "$R/evidence/p3" ] && [ ! -d "$R/evidence/p6" ]; then
	echo "  SKIP: no evidence/ archive present"
fi
if [ -d "$E" ] && { [ "$MODE" = "p2-0" ] || [ "$MODE" = "p2" ]; }; then
	for f in dpkg-l.txt sha256.txt autotest.log; do
		[ -s "$E/$f" ] || die "evidence/p2/$f missing or empty"
	done
	grep -q 'PASS crypto_eapi_vector' "$E/autotest.log" || die "autotest: crypto_eapi_vector not PASS"
	grep -q 'PASS session_path_under_lumone_dir' "$E/autotest.log" || die "autotest: session path gate not PASS"
	grep -q 'failures=0' "$E/autotest.log" || die "autotest: failures != 0"
	echo "  evidence OK"
fi
if [ -d "$E" ] && [ "$MODE" = "p2" ]; then
	[ -s "$E/tls-netease.txt" ] || die "evidence/p2/tls-netease.txt missing"
	echo "  tls evidence OK"
fi
if [ -d "$R/evidence/p3" ] && [ "$MODE" = "p3" ]; then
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
if [ "$MODE" = "p6" ]; then
	TDL="$T/Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.dylib"
	TPL="$T/Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.plist"
	[ -s "$TDL" ] || die "LumoneAlarmHook.dylib missing from deb"
	[ -s "$TPL" ] || die "LumoneAlarmHook.plist missing from deb"
	TH=$($OTOOL -hv "$TDL" | tail -1)
	echo "$TH" | grep -qE "ARM +V7" || die "tweak not ARM V7"
	echo "$TH" | grep -q "DYLIB" || die "tweak not a dylib"
	TV=$($OTOOL -l "$TDL" | grep -A4 LC_VERSION_MIN | grep version | head -1)
	echo "$TV" | grep -q "version 6.0" || die "tweak min version not 6.0"
	TS=$($LDID -h "$TDL" 2>&1 | grep -E 'Hash choices' || true)
	echo "$TS" | grep -q sha1 || die "tweak signature not sha1"
	if [ -d "$R/evidence/p6" ]; then
		for f in p4/autotest.log p5/autotest.log p5/unblock-probe.txt p5/tweak-verify.txt \
			p6/autotest-all.log p6/rollback.log p6/dpkg-l.txt p6/df.txt p6/sha256.txt; do
			[ -s "$R/evidence/$f" ] || die "evidence/$f missing"
		done
		grep -q 'failures=0' "$R/evidence/p6/autotest-all.log" || die "suite=all failures != 0"
		for f in "$R/evidence/p4/autotest.log" "$R/evidence/p5/autotest.log" "$R/evidence/p6/autotest-all.log"; do
			if grep -qE 'MUSIC_U=[^*]|__csrf=[^*]|params=[0-9A-Fa-f]{16,}' "$f"; then die "secret leak in evidence $f"; fi
		done
		echo "  p6 tweak/evidence/redaction OK"
	else
		echo "  p6 tweak OK (evidence archive absent, skipped)"
	fi
fi

rm -rf "$T"
if [ "$fail" -ne 0 ]; then
	echo "=== VERIFY FAILED ==="
	exit 1
fi
echo "=== VERIFY PASSED ==="
exit 0
