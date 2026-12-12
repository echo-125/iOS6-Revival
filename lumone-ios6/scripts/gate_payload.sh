#!/bin/bash
# Gate the binary that actually ships inside the .deb (not the build tree).
set -u
cd /mnt/d/workspace/agent/ios6/lumone-ios6 || exit 1
export THEOS=/root/theos
TC="$THEOS/toolchain/linux/iphone/bin"
DEB=packages/com.lumone.ios6_2.0.0_iphoneos-arm.deb

rm -rf /tmp/gd && mkdir -p /tmp/gd
dpkg-deb -x "$DEB" /tmp/gd || exit 1
APP=/tmp/gd/var/mobile/LegacyApps/LumoneIOS6.app
BIN="$APP/LumoneIOS6"

echo "=== payload binary ==="
ls -l "$BIN"
sha256sum "$BIN"
echo "--- signature ---"
"$TC/ldid" -h "$BIN" 2>&1 | grep -i 'hash choices' || echo "(none)"
echo
echo "=== ui_gate on the shipped .app ==="
bash scripts/ui_gate.sh "$APP" /tmp/gate_payload.log 2>&1 | tail -6
