#!/bin/bash
# P0 probe: toolchain, disk, and whether the pinned tarballs are reachable.
set -u
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

echo "=== toolchain ==="
"$TC/clang" --version | head -1
for t in ar ranlib lipo otool size nm ld strip; do
    printf '  %-8s ' "$t"
    if [ -x "$TC/$t" ]; then echo OK; else echo MISSING; fi
done

echo
echo "=== sdk ==="
if [ -d "$SDK" ]; then
    echo "  SDK present: $SDK"
    ls "$SDK/SDKSettings.plist" >/dev/null 2>&1 && echo "  SDKSettings.plist OK" || echo "  SDKSettings.plist MISSING"
    ls "$SDK/usr/lib/libz.dylib" "$SDK/usr/lib/libz.tbd" 2>/dev/null || echo "  (zlib stub name differs)"
else
    echo "  SDK MISSING"
fi

echo
echo "=== disk space ==="
df -h "$HOME" | tail -1
echo "  free bytes: $(df -k "$HOME" | tail -1 | awk '{print $4*1024}')"

echo
echo "=== host tools for builds ==="
for t in perl make gcc curl tar xz; do
    printf '  %-6s ' "$t"; command -v "$t" || echo MISSING
done

echo
echo "=== tarball reachability (HEAD only) ==="
curl -sSI -m 25 -o /dev/null -w '  openssl-3.5.8 %{http_code} size=%{size_download}\n' \
  https://github.com/openssl/openssl/releases/download/openssl-3.5.8/openssl-3.5.8.tar.gz || echo "  openssl HEAD failed"
curl -sSI -m 25 -o /dev/null -w '  curl-8.23.0   %{http_code}\n' \
  https://curl.se/download/curl-8.23.0.tar.xz || echo "  curl HEAD failed"
curl -sSI -m 25 -o /dev/null -w '  cacert.pem    %{http_code}\n' \
  https://curl.se/ca/cacert.pem || echo "  cacert HEAD failed"
