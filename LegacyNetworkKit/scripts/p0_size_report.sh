#!/bin/bash
# P0 size report: static lib contribution vs final binary.
set -u
R=/mnt/d/workspace/agent/ios6
TC=/root/theos/toolchain/linux/iphone/bin

echo "=== static libraries (input) ==="
total=0
for f in "$R"/LegacyNetworkKit/prebuilt/lib/armv7/*.a; do
    s=$(stat -c %s "$f")
    total=$((total + s))
    printf '  %-14s %9d bytes  %6d KB\n' "$(basename "$f")" "$s" "$((s/1024))"
done
printf '  %-14s %9d bytes  %6d KB\n' TOTAL "$total" "$((total/1024))"

echo
echo "=== final binary (output) ==="
# LNKPoC was removed from the workspace after the Lumone release sealed; its
# measurements are preserved in REPORT.md. Fall back to the WeatherIOS6 binary,
# which also statically links the same three archives.
if [ -d "$R/LNKPoC" ]; then
    BIN=$(find "$R"/LNKPoC/.theos/obj -name 'LNKPoC' -type f -path '*armv7*' | head -1)
elif [ -d "$R/WeatherIOS6" ]; then
    BIN=$(find "$R"/WeatherIOS6/.theos/obj -name 'MyWeather' -type f -path '*armv7*' | head -1)
    echo "  (LNKPoC absent; measuring WeatherIOS6 instead)"
else
    BIN=""
fi
if [ -z "${BIN:-}" ] || [ ! -f "$BIN" ]; then
    echo "  no built binary found (build a consumer app first)"
    exit 0
fi
echo "  $BIN"
s=$(stat -c %s "$BIN")
printf '  stripped size: %d bytes (%d KB)\n' "$s" "$((s/1024))"

echo
echo "=== what the binary links dynamically ==="
"$TC/otool" -L "$BIN" 2>/dev/null

echo
echo "=== text/data sections ==="
"$TC/size" -m "$BIN" 2>/dev/null | head -6

echo
echo "=== did openssl/curl code actually get pulled in? ==="
for sym in _SSL_CTX_new _curl_easy_init _EVP_DigestInit_ex _compress2 _deflate; do
    printf '  %-22s ' "$sym"
    if "$TC/llvm-nm" -a "$BIN" 2>/dev/null | grep -q " $sym$"; then echo present; else echo absent; fi
done

echo
echo "=== deb size ==="
if [ -d "$R/LNKPoC" ]; then
    ls -l "$R"/LNKPoC/packages/*.deb 2>/dev/null
else
    ls -l "$R"/WeatherIOS6/packages/*.deb 2>/dev/null || echo "  (no .deb built yet)"
fi
