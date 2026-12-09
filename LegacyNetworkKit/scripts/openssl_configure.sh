#!/bin/bash
# Configure OpenSSL 3.5.8 for ios armv7.
#
# Key facts learned from the toolchain:
#  - the Theos clang is a Linux native clang: -arch armv7 alone yields host ELF,
#    so the -target form is required
#  - OpenSSL's ios-cross target hardcodes CC => "cc" and adds
#    -isysroot "$(CROSS_TOP)/SDKs/$(CROSS_SDK)", so CROSS_TOP must be valid at
#    BOTH configure and make time
#  - $TC/ar is the ancient cctools ar and shells out to a missing
#    aarch64-apple-darwin14-ranlib, so llvm-ar/llvm-ranlib must be used
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src/openssl-3.5.8"
OUT="$BUILD/out/openssl-armv7"
OBJ="$BUILD/obj/openssl-armv7"
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

mkdir -p "$OUT" "$OBJ/SDKs"
[ -e "$OBJ/SDKs/iPhoneOS.sdk" ] || ln -s "$SDK" "$OBJ/SDKs/iPhoneOS.sdk"

# a shim dir so that the target's CC="cc" resolves to the Theos clang
SHIM="$OBJ/bin"
mkdir -p "$SHIM"
cat > "$SHIM/cc" <<SHIMEOF
#!/bin/sh
exec "$TC/clang" -target armv7-apple-ios6.0 -miphoneos-version-min=6.0 "\$@"
SHIMEOF
chmod +x "$SHIM/cc"

export PATH="$SHIM:$PATH"
export CROSS_TOP="$OBJ"
export CROSS_SDK="iPhoneOS.sdk"
export CROSS_COMPILE=""
export AR="$TC/llvm-ar"
export RANLIB="$TC/llvm-ranlib"

cd "$SRC"
make clean >/dev/null 2>&1 || true
find . -name '*.d' -delete 2>/dev/null || true

echo "=== configure ==="
perl ./Configure ios-cross \
    no-shared no-dso no-asm no-async no-tests no-engine no-module \
    -DBROKEN_CLANG_ATOMICS \
    no-legacy no-deprecated no-cms no-ts no-srp no-ocsp no-comp \
    no-gost no-sm2 no-sm3 no-sm4 no-camellia no-idea no-seed no-aria \
    no-bf no-cast no-rc2 no-rc4 no-des \
    --prefix="$OUT" \
    --libdir=lib \
    --openssldir=/etc/ssl \
    --with-rand-seed=devrandom \
    -O2

echo
echo "=== resulting toolchain lines ==="
grep -E '^(CC|AR|RANLIB|CFLAGS)=' Makefile | head -6

echo
echo "=== smoke compile via the configured CC ==="
cat > /tmp/ossl_smoke2.c <<'EOF'
#include <stdio.h>
int ossl_smoke2(void){ FILE *f = 0; return f != 0; }
EOF
"$SHIM/cc" -isysroot "$OBJ/SDKs/$CROSS_SDK" -c /tmp/ossl_smoke2.c -o /tmp/ossl_smoke2.o
file /tmp/ossl_smoke2.o
