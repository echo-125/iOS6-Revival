#!/bin/bash
# Build OpenSSL libcrypto/libssl. CROSS_TOP/PATH must be exported again here
# because the Makefile expands them at make time, not configure time.
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src/openssl-3.5.8"
OUT="$BUILD/out/openssl-armv7"
OBJ="$BUILD/obj/openssl-armv7"
TC=/root/theos/toolchain/linux/iphone/bin
SHIM="$OBJ/bin"
LOG="$BUILD/logs"
mkdir -p "$LOG"

export PATH="$SHIM:$PATH"
export CROSS_TOP="$OBJ"
export CROSS_SDK="iPhoneOS.sdk"
export CROSS_COMPILE=""
export AR="$TC/llvm-ar"
export RANLIB="$TC/llvm-ranlib"

cd "$SRC"

echo "=== build_libs ==="
make -j"$(nproc)" build_libs > "$LOG/openssl-build.log" 2>&1 || {
    echo "BUILD FAILED. errors:" >&2
    grep -E 'error:|Error [0-9]' "$LOG/openssl-build.log" | head -25 >&2
    exit 1
}
echo "  build OK"

echo
echo "=== install_dev ==="
make install_dev > "$LOG/openssl-install.log" 2>&1 || {
    echo "INSTALL FAILED:" >&2
    tail -20 "$LOG/openssl-install.log" >&2
    exit 1
}
echo "  install OK"

echo
echo "=== artifacts ==="
ls -l "$OUT/lib/" 2>/dev/null

echo
echo "=== arch check ==="
for lib in libcrypto.a libssl.a; do
    f="$OUT/lib/$lib"
    if [ -f "$f" ]; then
        printf '  %-14s ' "$lib"
        "$TC/lipo" -info "$f" 2>/dev/null || echo "(lipo: not a fat file, checking member)"
        printf '    first member: '
        "$TC/llvm-ar" p "$f" 2>/dev/null | head -c 16 | od -An -c | head -1
    fi
done
