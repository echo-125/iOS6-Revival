#!/bin/bash
# Configure and build libcurl 8.23.0 statically for armv7 iOS 6.
# Links our OpenSSL 3.5.8 and our zlib 1.3.2: the SDK's zlib 1.2.5 is too old
# for curl 8.23 (needs ZLIB_VERNUM >= 0x1252 and z_const).
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src/curl-8.23.0"
SSL="$BUILD/out/openssl-armv7"
ZLIB="$BUILD/out/zlib-armv7"
OUT="$BUILD/out/curl-armv7"
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk
LOG="$BUILD/logs"
mkdir -p "$OUT" "$LOG"

cd "$SRC"
make distclean >/dev/null 2>&1 || true

export CC="$TC/clang"
export CFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -O2 -fno-common -DHAVE_BUILTIN_AVAILABLE=0 -I$SSL/include -I$ZLIB/include"
export CPPFLAGS="-DHAVE_BUILTIN_AVAILABLE=0 -I$SSL/include -I$ZLIB/include"
export LDFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -L$SSL/lib -L$ZLIB/lib"
export LIBS="-lz -lssl -lcrypto"
export AR="$TC/llvm-ar"
export RANLIB="$TC/llvm-ranlib"

echo "=== configure ==="
./configure \
    --host=armv7-apple-ios6.0 \
    --prefix="$OUT" \
    --disable-shared --enable-static \
    --with-ssl="$SSL" \
    --with-zlib="$ZLIB" \
    --without-ca-bundle --without-ca-path --without-ca-fallback \
    --without-libpsl --without-libssh2 --without-libidn2 \
    --without-zstd --without-brotli --without-nghttp2 \
    --disable-ldap --disable-ldaps --disable-rtsp --disable-dict \
    --disable-telnet --disable-tftp --disable-pop3 --disable-imap \
    --disable-smtp --disable-gopher --disable-mqtt \
    --disable-manual --disable-ntlm-wb --disable-threaded-resolver \
    --without-librtmp --disable-alt-svc \
    > "$LOG/curl-configure.log" 2>&1 || {
        echo "CONFIGURE FAILED:" >&2
        tail -25 "$LOG/curl-configure.log" >&2
        exit 1
    }
echo "  configure OK"
grep -E '^\s+(SSL|zlib|HTTP2?|Protocols|Features):' "$LOG/curl-configure.log" | head -10 || true

echo
echo "=== build lib ==="
make -C lib -j"$(nproc)" > "$LOG/curl-build.log" 2>&1 || {
    echo "BUILD FAILED:" >&2
    grep -E 'error:|Error [0-9]|undefined symbol' "$LOG/curl-build.log" | head -25 >&2
    exit 1
}
echo "  build OK"

echo
echo "=== install ==="
mkdir -p "$OUT/lib" "$OUT/include/curl"
cp -f lib/.libs/libcurl.a "$OUT/lib/"
cp -f include/curl/*.h "$OUT/include/curl/"

echo
echo "=== artifacts ==="
ls -l "$OUT/lib/"
echo
printf 'arch: '
"$TC/lipo" -info "$OUT/lib/libcurl.a" 2>/dev/null || echo unknown
