#!/bin/bash
# Build zlib 1.3.2 for armv7 iOS 6.
# The SDK ships zlib 1.2.5 (ZLIB_VERNUM 0x1250, no z_const) which curl 8.23
# rejects, so zlib must be built from source.
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src"
OUT="$BUILD/out/zlib-armv7"
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk
LOG="$BUILD/logs"
mkdir -p "$OUT" "$LOG"

cd "$SRC"
if [ ! -d zlib-1.3.2 ]; then
    echo "=== fetching zlib 1.3.2 ==="
    rm -f zlib-1.3.2.tar.*
    # zlib.net sometimes serves an HTML interstitial; the GitHub release is a
    # stable gzip tarball with a fixed sha256.
    curl -fL --retry 3 -m 600 -o zlib-1.3.2.tar.gz \
        https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz
    echo "  file type: $(file -b zlib-1.3.2.tar.gz)"
    echo "  sha256:    $(sha256sum zlib-1.3.2.tar.gz | awk '{print $1}')"
    tar xzf zlib-1.3.2.tar.gz
    echo "  unpacked: $(ls -d zlib-1.3.2 2>/dev/null || echo FAILED)"
fi

cd zlib-1.3.2
make distclean >/dev/null 2>&1 || true

echo "=== configure/build ==="
CC="$TC/clang" \
CFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -O2 -fno-common" \
AR="$TC/llvm-ar" \
RANLIB="$TC/llvm-ranlib" \
./configure --static --prefix="$OUT" > "$LOG/zlib-configure.log" 2>&1

CC="$TC/clang" \
CFLAGS="-target armv7-apple-ios6.0 -isysroot $SDK -miphoneos-version-min=6.0 -O2 -fno-common" \
AR="$TC/llvm-ar" \
RANLIB="$TC/llvm-ranlib" \
make -j"$(nproc)" libz.a > "$LOG/zlib-build.log" 2>&1 || {
    echo "BUILD FAILED:" >&2
    grep -E 'error:|Error [0-9]' "$LOG/zlib-build.log" | head -20 >&2
    exit 1
}

mkdir -p "$OUT/lib" "$OUT/include"
cp -f libz.a "$OUT/lib/"
cp -f zlib.h zconf.h "$OUT/include/"

echo
echo "=== artifacts ==="
ls -l "$OUT/lib/" "$OUT/include/"
echo
printf 'arch: '
"$TC/lipo" -info "$OUT/lib/libz.a" 2>/dev/null || echo unknown
echo -n 'version: '
grep 'define ZLIB_VERSION' "$OUT/include/zlib.h"
