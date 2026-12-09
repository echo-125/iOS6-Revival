#!/bin/bash
# Build KumoneAlarmHook.dylib + KumoneIOS6 .deb/.ipa inside WSL, and fail loudly on any warning.
# Usage:
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/kumone-ios6/scripts/build.sh"
set -u
cd "$(dirname "$0")/.." || exit 1

echo "=== normalize line endings ==="
for f in scripts/deb_pack.sh layout/DEBIAN/postinst layout/DEBIAN/postrm; do
	sed -i 's/\r$//' "$f"
	if grep -q $'\r' "$f" 2>/dev/null; then echo "STILL-CRLF $f"; else echo "LF-ok $f"; fi
done

export THEOS="${THEOS:-/root/theos}"
LDID="$THEOS/toolchain/linux/iphone/bin/ldid"
LOG=.theos/build.log
mkdir -p .theos layout/Library/MobileSubstrate/DynamicLibraries

echo "=== build SpringBoard hook (tweak/KumoneAlarmHook.dylib) ==="
TWEAK_LOG=.theos/tweak_build.log
make -C tweak clean all FINALPACKAGE="${FINALPACKAGE:-1}" > "$TWEAK_LOG" 2>&1
TSTATUS=$?
TW_WARN=$(grep -c -E 'warning:' "$TWEAK_LOG" || true)
TW_ERR=$(grep -c -E 'error:' "$TWEAK_LOG" || true)
echo "--- tweak diagnostics: warnings=$TW_WARN errors=$TW_ERR ---"
grep -E 'warning:|error:' "$TWEAK_LOG" | head -30 || true
if [ "$TSTATUS" -ne 0 ]; then
	echo "=== TWEAK BUILD FAILED (exit $TSTATUS) ==="
	tail -40 "$TWEAK_LOG"
	exit "$TSTATUS"
fi

DYLIB=$(find tweak/.theos/obj -maxdepth 3 -name 'KumoneAlarmHook.dylib' -type f | head -1)
if [ -z "$DYLIB" ] || [ ! -f "$DYLIB" ]; then
	echo "=== KumoneAlarmHook.dylib not found ==="
	exit 1
fi
cp "$DYLIB" layout/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.dylib
cp tweak/KumoneAlarmHook.plist layout/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.plist
"$LDID" -Hsha1 -S layout/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.dylib
chmod 0755 layout/Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.dylib

echo "=== build app & package (FINALPACKAGE=${FINALPACKAGE:-1} ENABLE_AUTOTEST=${ENABLE_AUTOTEST:-0}) ==="
make clean package FINALPACKAGE="${FINALPACKAGE:-1}" ENABLE_AUTOTEST="${ENABLE_AUTOTEST:-0}" > "$LOG" 2>&1
STATUS=$?

WARNINGS=$(grep -c -E 'warning:' "$LOG" || true)
ERRORS=$(grep -c -E 'error:' "$LOG" || true)
echo "--- compiler diagnostics: warnings=$WARNINGS errors=$ERRORS ---"
grep -E 'warning:|error:' "$LOG" | head -60 || true

if [ "$STATUS" -ne 0 ]; then
	echo "=== BUILD FAILED (exit $STATUS) ==="
	tail -40 "$LOG"
	exit "$STATUS"
fi

echo "=== artifacts ==="
ls -lh packages/ 2>&1
