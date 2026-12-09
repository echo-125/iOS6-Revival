#!/bin/bash
# Diagnose: does clang 11 actually cross-compile to armv7, and which arch tools work?
set -u
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

echo "=== 1. clang -target armv7-apple-ios6.0 ==="
cat > /tmp/t.c <<'EOF'
int f(void){return 42;}
EOF
"$TC/clang" -target armv7-apple-ios6.0 -isysroot "$SDK" -miphoneos-version-min=6.0 -c /tmp/t.c -o /tmp/t.o 2>&1 && echo "  compile OK" || echo "  compile FAILED"
file /tmp/t.o
"$TC/otool" -hv /tmp/t.o 2>/dev/null | head -3

echo
echo "=== 2. is -arch armv7 alone enough? ==="
"$TC/clang" -arch armv7 -isysroot "$SDK" -c /tmp/t.c -o /tmp/t2.o 2>/dev/null && file /tmp/t2.o || echo "  failed"

echo
echo "=== 3. archivers ==="
for t in ar ranlib llvm-ar llvm-ranlib libtool; do
    printf '  %-12s ' "$t"
    if [ -x "$TC/$t" ]; then echo "OK ($("$TC/$t" --version 2>&1 | head -1))"; else echo MISSING; fi
done

echo
echo "=== 4. llvm-ar test ==="
"$TC/llvm-ar" qc /tmp/t.a /tmp/t.o 2>&1 && echo "  llvm-ar OK" || echo "  llvm-ar FAILED"
"$TC/llvm-ranlib" /tmp/t.a 2>&1 && echo "  llvm-ranlib OK" || echo "  llvm-ranlib FAILED"

echo
echo "=== 5. ar wrapper failure reason ==="
"$TC/ar" --version 2>&1 | head -2
