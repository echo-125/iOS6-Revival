#!/bin/bash
# P0 verification: sizes, undefined symbols, and iOS-6 availability risks.
set -u
B="$HOME/lnk-build"
TC=/root/theos/toolchain/linux/iphone/bin
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

LIBS="$B/out/openssl-armv7/lib/libssl.a $B/out/openssl-armv7/lib/libcrypto.a $B/out/curl-armv7/lib/libcurl.a $B/out/zlib-armv7/lib/libz.a"

echo "=== sizes ==="
for f in $LIBS; do
    printf '  %-14s %10s bytes  %8s KB\n' "$(basename "$f")" "$(stat -c %s "$f")" "$(( $(stat -c %s "$f") / 1024 ))"
done
printf '  %-14s %10s bytes\n' TOTAL "$(( $(cat $LIBS | wc -c) ))"

echo
echo "=== arch of each ==="
for f in $LIBS; do
    printf '  %-14s ' "$(basename "$f")"
    "$TC/lipo" -info "$f" 2>/dev/null | sed 's/.*architecture: //'
done

echo
echo "=== undefined symbols across all four libs (unique, sorted) ==="
"$TC/llvm-nm" -u $LIBS 2>/dev/null | awk '{print $NF}' | grep -v '^$' | sort -u > /tmp/lnk_undef.txt
wc -l < /tmp/lnk_undef.txt

echo
echo "=== iOS 6 risk symbols present? ==="
for sym in getentropy clock_gettime __builtin_available arc4random_buf getrandom sysctl CCRandomGenerateBytes posix_spawnp; do
    n=$(grep -c "^_$sym\$" /tmp/lnk_undef.txt 2>/dev/null || echo 0)
    printf '  %-16s %s\n' "$sym" "$([ "$n" -gt 0 ] && echo "PRESENT in undefined" || echo 'absent')"
done

echo
echo "=== do those symbols exist in the iOS 6.1 SDK dylibs? ==="
for pair in "getentropy:usr/lib/libSystem.B.dylib" "clock_gettime:usr/lib/libSystem.B.dylib" "arc4random_buf:usr/lib/libSystem.B.dylib"; do
    sym="${pair%%:*}"; lib="${pair##*:}"
    printf '  %-16s in %s: ' "$sym" "$(basename "$lib")"
    if [ -e "$SDK/$lib" ]; then
        c=$("$TC/llvm-nm" -gU "$SDK/$lib" 2>/dev/null | grep -c "_$sym\$" || true)
        echo "$c"
    else
        echo "lib missing"
    fi
done

echo
echo "=== full undefined list (first 60) ==="
head -60 /tmp/lnk_undef.txt
