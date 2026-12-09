#!/bin/bash
# Configure and build libcurl 8.23.0 statically for armv7 iOS 6,
# linking the OpenSSL 3.5.8 we just built and the SDK's own zlib.
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src/curl-8.23.0"
SSL="$BUILD/out/openssl-armv7"
OUT="$BUILD/out/curl-armv7"
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk
LOG="$BUILD/logs"
mkdir -p "$OUT" "$LOG"

cd "$SRC"
make distclean >/dev/null 2>&1 || true

export CC="$TC/clang"
export CFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -O2 -fno-common -DHAVE_BUILTIN_AVAILABLE=0 -I$SSL/include"
export CPPFLAGS="-DHAVE_BUILTIN_AVAILABLE=0 -I$SSL/include"
export LDFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -L$SSL/lib"
export LIBS="-lssl -lcrypto -lz"
export AR="$TC/llvm-ar"
export RANLIB="$TC/llvm-ranlib"
export PKG_CONFIG_PATH=""

echo "=== configure ==="
./configure \
    --host=armv7-apple-ios6.0 \
    --prefix="$OUT" \
    --disable-shared --enable-static \
    --with-ssl="$SSL" \
    --with-zlib \
    --without-ca-bundle --without-ca-path --without-ca-fallback \
    --without-libpsl --without-libssh2 --without-libidn2 \
    --without-zstd --without-brotli --without-nghttp2 \
    --disable-ldap --disable-ldaps --disable-rtsp --disable-dict \
    --disable-telnet --disable-tftp --disable-pop3 --disable-imap \
    --disable-smtp --disable-gopher --disable-mqtt \
    --disable-manual --disable-ntlm-wb --disable-threaded-resolver \
    --without-librtmp --without-winidn --disable-alt-svc \
    > "$LOG/curl-configure.log" 2>&1 || {
        echo "CONFIGURE FAILED:" >&2
        tail -30 "$LOG/curl-configure.log" >&2
        exit 1
    }
echo "  configure OK"

echo
echo "=== protocol / feature summary ==="
grep -E '^\s+(SSL|HTTP2?|zlib|brotli|CA bundle|CA path|Protocols|Features)' "$LOG/curl-configure.log" | head -20 || true
grep -A 2 'protocols:' "$LOG/curl-configure.log" | head -5 || true
