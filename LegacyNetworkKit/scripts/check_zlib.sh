#!/bin/bash
SDK=/root/theos/sdks/iPhoneOS6.1.sdk

echo "=== zlib dylib in SDK ==="
ls -l "$SDK/usr/lib/libz"* 2>/dev/null || echo "  none"

echo
echo "=== is it a real Mach-O or a stub? ==="
for f in "$SDK/usr/lib/libz.dylib"; do
    [ -e "$f" ] && file "$f"
done

echo
echo "=== exported symbols count ==="
/root/theos/toolchain/linux/iphone/bin/nm -gU "$SDK/usr/lib/libz.dylib" 2>/dev/null | wc -l

echo
echo "=== zlib headers anywhere in SDK ==="
find "$SDK" -name 'zlib.h' -o -name 'zconf.h' 2>/dev/null | head

echo
echo "=== other compression libs present ==="
ls "$SDK/usr/lib/" 2>/dev/null | grep -iE 'z|bz2|lzma' | head
