#!/bin/bash
# Complete clean build. ENABLE_AUTOTEST defaults to 0; set to 1 for the in-app runner.
set -u
cd "$(dirname "$0")/.." || exit 1
export THEOS="${THEOS:-/root/theos}"
ENABLE_AUTOTEST="${ENABLE_AUTOTEST:-0}"

case "$ENABLE_AUTOTEST" in
    0|1) ;;
    *) echo "ENABLE_AUTOTEST must be 0 or 1 (got: $ENABLE_AUTOTEST)" >&2; exit 2 ;;
esac

mkdir -p .theos
LOG=".theos/build-autotest-${ENABLE_AUTOTEST}.log"
rm -f "$LOG"
echo "=== make clean package FINALPACKAGE=1 ENABLE_AUTOTEST=$ENABLE_AUTOTEST ==="
make clean package FINALPACKAGE=1 ENABLE_AUTOTEST="$ENABLE_AUTOTEST" > "$LOG" 2>&1
rc=$?
tail -40 "$LOG"
if [ $rc -ne 0 ]; then
    echo "--- build failed; full log: $(pwd)/$LOG ---" >&2
    exit $rc
fi

printf '%s' "$ENABLE_AUTOTEST" > .theos/last_build_mode
DEB=$(ls -t packages/com.piliplus.ios6_*.deb 2>/dev/null | head -1)
if [ -z "$DEB" ] || [ ! -f "$DEB" ]; then
    echo "build succeeded but no com.piliplus.ios6_*.deb was produced" >&2
    exit 1
fi

echo "=== BUILD OK ==="
echo "ENABLE_AUTOTEST=$ENABLE_AUTOTEST"
echo "deb=$DEB"
ls -lh "$DEB"
