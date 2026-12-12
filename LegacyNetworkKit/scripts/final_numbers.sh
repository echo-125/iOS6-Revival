#!/bin/bash
# Collect the final numbers for the P1-P4 report.
set -u
R=/mnt/d/workspace/agent/ios6
TC=/root/theos/toolchain/linux/iphone/bin

echo "=== static libraries ==="
tot=0
for f in "$R"/LegacyNetworkKit/prebuilt/lib/armv7/*.a; do
    s=$(stat -c %s "$f"); tot=$((tot+s))
    printf '  %-14s %8d KB\n' "$(basename "$f")" "$((s/1024))"
done
printf '  %-14s %8d KB\n' TOTAL "$((tot/1024))"

echo
echo "=== LNKPoC binary and deb ==="
# LNKPoC was removed from the workspace after the Lumone release sealed; the
# numbers it produced are recorded in REPORT.md. Report absence instead of
# emitting an empty/broken line.
if [ -d "$R/LNKPoC" ]; then
    B=$(find "$R"/LNKPoC/.theos/obj -name LNKPoC -type f -path '*armv7*' | head -1)
    [ -n "$B" ] && printf '  binary: %d KB\n' "$(( $(stat -c %s "$B") / 1024 ))"
    ls -l "$R"/LNKPoC/packages/*.deb 2>/dev/null | awk '{printf "  deb:    %d KB  %s\n", $5/1024, $9}'
else
    echo "  (LNKPoC harness not present; historical figures in REPORT.md)"
fi

echo
echo "=== WeatherIOS6 binary and deb (with LNK linked) ==="
B2=$(find "$R"/WeatherIOS6/.theos/obj -name MyWeather -type f -path '*armv7*' | head -1)
[ -n "$B2" ] && printf '  binary: %d KB\n' "$(( $(stat -c %s "$B2") / 1024 ))"
ls -l "$R"/WeatherIOS6/packages/com.you.myweather*.deb 2>/dev/null | awk '{printf "  deb:    %d KB  %s\n", $5/1024, $9}'

echo
echo "=== dynamic dependencies of the Weather binary (must be system only) ==="
[ -n "$B2" ] && "$TC/otool" -L "$B2" 2>/dev/null | sed -n '2,20p' | sed 's/^/  /'

echo
echo "=== module tree ==="
du -sh "$R"/LegacyNetworkKit/prebuilt "$R"/LegacyNetworkKit/resources 2>/dev/null
find "$R"/LegacyNetworkKit -maxdepth 1 -type f | sed "s|$R/||" | sed 's/^/  /'
