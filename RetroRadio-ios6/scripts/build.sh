#!/usr/bin/env bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
cd "$R"

export THEOS="${THEOS:-/root/theos}"
AUTOTEST="${ENABLE_AUTOTEST:-0}"
CLEAN="${CLEAN:-1}"

mkdir -p "$R/.theos" "$R/packages"

if [[ "$CLEAN" == "1" ]]; then
    rm -f "$R"/packages/com.example.retroradio_*.deb "$R"/packages/RetroRadio.ipa
    make clean FINALPACKAGE=1 ENABLE_AUTOTEST="$AUTOTEST" > "$R/.theos/clean.log" 2>&1 || true
fi

echo "=== Building RetroRadio (ENABLE_AUTOTEST=$AUTOTEST) ==="
make package FINALPACKAGE=1 ENABLE_AUTOTEST="$AUTOTEST" > "$R/.theos/build.log" 2>&1 || {
    echo "BUILD FAILED! Tail of .theos/build.log:" >&2
    tail -n 60 "$R/.theos/build.log" >&2
    exit 1
}

echo "$AUTOTEST" > "$R/.theos/last_build_mode"

DEB=$(ls -t "$R"/packages/com.example.retroradio_*.deb 2>/dev/null | head -1)
if [[ -z "$DEB" ]]; then
    echo "FATAL: no .deb produced in packages/" >&2
    exit 1
fi

# Package .ipa wrapper from .deb payload for convenient sideloading
TMP_IPA=$(mktemp -d "$R/.theos/ipa.XXXXXX")
trap 'rm -rf "$TMP_IPA"' EXIT
dpkg-deb -x "$DEB" "$TMP_IPA/extract"
APP_SRC="$TMP_IPA/extract/var/mobile/LegacyApps/RetroRadio.app"
if [[ -d "$APP_SRC" ]]; then
    mkdir -p "$TMP_IPA/Payload"
    cp -a "$APP_SRC" "$TMP_IPA/Payload/RetroRadio.app"
    (cd "$TMP_IPA" && zip -qry "$R/packages/RetroRadio.ipa" Payload)
fi

echo "Build complete:"
ls -lh "$DEB" "$R/packages/RetroRadio.ipa" 2>/dev/null || ls -lh "$DEB"
# Show only non-empty warnings/notices
grep -E 'warning:|error:|Notice:' "$R/.theos/build.log" | tail -n 20 || true
