#!/bin/bash
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

echo "=== SDK zlib version macros ==="
grep -E 'ZLIB_VERSION|ZLIB_VERNUM|define ZLIB_VER_' "$SDK/usr/include/zlib.h" | head -5

echo
echo "=== z_const defined? ==="
grep -n 'z_const' "$SDK/usr/include/zconf.h" "$SDK/usr/include/zlib.h" 2>/dev/null | head -5 || echo "  z_const NOT defined"

echo
echo "=== curl's requirement check ==="
sed -n '55,75p' "$HOME/lnk-build/src/curl-8.23.0/lib/content_encoding.c"
