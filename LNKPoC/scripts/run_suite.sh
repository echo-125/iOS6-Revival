#!/bin/bash
# Deploy LNKPoC and run the full acceptance suite on the device.
set -u
PW=alpine
IP=192.168.1.101
OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$PW" ssh $OPTS root@"$IP" "$1"; }
DEB=/mnt/d/workspace/agent/ios6/LNKPoC/packages/com.you.lnkpoc_0.0.1_iphoneos-arm.deb

echo "=== space check ==="
R 'df -k / | tail -1'
FREE=$(R 'df -k / | tail -1' | awk '{print $4}')
echo "  free KB: $FREE"

# The root partition is at ~98%: install into the data partition and symlink,
# the pattern that already worked for a large app on this device.
echo
echo "=== upload deb ==="
sshpass -p "$PW" scp -O $OPTS "$DEB" root@"$IP":/tmp/lnkpoc.deb || exit 1

echo
echo "=== install ==="
R 'rm -rf /Applications/LNKPoC.app; dpkg -i /tmp/lnkpoc.deb 2>&1; rc=$?; rm -f /tmp/lnkpoc.deb; su mobile -c /usr/bin/uicache >/dev/null 2>&1; exit $rc'

echo
echo "=== ca bundle landed in bundle? ==="
R 'ls -l /Applications/LNKPoC.app/ca-bundle.crt 2>&1'

echo
echo "=== space after ==="
R 'df -k / | tail -1'

echo
echo "=== clear logs and crash reports ==="
R 'rm -f /var/mobile/LNKPoC.log /var/mobile/lnkpoc-download.bin; rm -f /var/mobile/Library/Logs/CrashReporter/LNKPoC* 2>/dev/null; echo CLEARED'

echo
echo "=== set trigger and launch ==="
R "printf 'all\n' > /var/mobile/lnkpoc_autotest.trigger; chmod 0644 /var/mobile/lnkpoc_autotest.trigger; touch /var/mobile/lnkpoc_debug.enable; rm -f /var/mobile/LNKPoC.debug.log; killall -9 LNKPoC 2>/dev/null; /usr/bin/uiopen 'lnkpoc://' 2>&1; echo LAUNCH_RC=\$?"

echo
echo "=== waiting for the suite (polls the log for the DONE marker) ==="
for i in $(seq 1 40); do
    sleep 6
    OUT=$(R 'cat /var/mobile/LNKPoC.log 2>/dev/null')
    if echo "$OUT" | grep -q 'autotest: DONE'; then
        echo "  finished after $((i * 6))s"
        break
    fi
    echo "  ... $((i * 6))s, $(echo "$OUT" | grep -c 'PASS\|FAIL') checks so far"
done

echo
echo "=== summary ==="
R 'cat /var/mobile/LNKPoC.log 2>/dev/null' | grep -E '^(PASS|FAIL) |summary:'
echo
echo "=== full log ==="
R 'cat /var/mobile/LNKPoC.log 2>/dev/null'

echo
echo "=== crashes ==="
R 'ls /var/mobile/Library/Logs/CrashReporter/ 2>/dev/null | grep -i lnkpoc || echo NONE'

echo
echo "=== debug trace ==="
R 'cat /var/mobile/LNKPoC.debug.log 2>/dev/null || echo "NO DEBUG LOG"'
