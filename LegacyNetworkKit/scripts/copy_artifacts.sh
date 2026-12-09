#!/bin/bash
# Copy build artifacts from the native build root into the workspace module tree.
set -euo pipefail

B="$HOME/lnk-build"
W="/mnt/d/workspace/agent/ios6/LegacyNetworkKit"

echo "=== workspace tree ==="
mkdir -p "$W/prebuilt/lib/armv7" \
         "$W/prebuilt/include/curl" \
         "$W/prebuilt/include/openssl" \
         "$W/prebuilt/include/zlib" \
         "$W/resources" "$W/src" "$W/include" "$W/scripts"

echo "=== static libs ==="
cp -fv "$B/out/openssl-armv7/lib/libssl.a"    "$W/prebuilt/lib/armv7/"
cp -fv "$B/out/openssl-armv7/lib/libcrypto.a" "$W/prebuilt/lib/armv7/"
cp -fv "$B/out/curl-armv7/lib/libcurl.a"      "$W/prebuilt/lib/armv7/"
cp -fv "$B/out/zlib-armv7/lib/libz.a"         "$W/prebuilt/lib/armv7/"

echo
echo "=== headers ==="
cp -fv "$B/out/curl-armv7/include/curl/"*.h "$W/prebuilt/include/curl/"
cp -fv "$B/out/openssl-armv7/include/openssl/"*.h "$W/prebuilt/include/openssl/"
cp -fv "$B/out/zlib-armv7/include/zlib.h" "$W/prebuilt/include/zlib/"
cp -fv "$B/out/zlib-armv7/include/zconf.h" "$W/prebuilt/include/zlib/"

echo
echo "=== ca bundle ==="
cp -fv "$B/src/cacert.pem" "$W/resources/ca-bundle.crt"
echo "  certs: $(grep -c 'BEGIN CERTIFICATE' "$W/resources/ca-bundle.crt")"

echo
echo "=== result ==="
ls -l "$W/prebuilt/lib/armv7/"
du -sh "$W/prebuilt" "$W/resources"
