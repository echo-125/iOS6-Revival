#!/bin/bash
# Deploy LNKPoC to the device and confirm it starts without Killed: 9.
set -u
PW=alpine
IP=192.168.1.101
OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$PW" ssh $OPTS root@"$IP" "$1"; }
DEB=/mnt/d/workspace/agent/ios6/LNKPoC/packages/com.you.lnkpoc_0.0.1_iphoneos-arm.deb

echo "=== device space before ==="
R 'df -k / /private/var'

echo
echo "=== clear old log and crash reports ==="
R 'rm -f /var/mobile/LNKPoC.log; rm -f /var/mobile/Library/Logs/CrashReporter/LNKPoC* 2>/dev/null; echo CLEARED'

echo
echo "=== upload ==="
sshpass -p "$PW" scp -O $OPTS "$DEB" root@"$IP":/tmp/lnkpoc.deb || { echo "SCP FAILED"; exit 1; }

echo
echo "=== install ==="
R 'dpkg -i /tmp/lnkpoc.deb 2>&1; rc=$?; rm -f /tmp/lnkpoc.deb; su mobile -c /usr/bin/uicache >/dev/null 2>&1; exit $rc' || { echo "DPKG FAILED"; exit 1; }

echo
echo "=== installed binary ==="
R 'ls -l /Applications/LNKPoC.app/LNKPoC'

echo
echo "=== space after ==="
R 'df -k /'

echo
echo "=== launch ==="
R 'killall -9 LNKPoC 2>/dev/null; /usr/bin/uiopen "lnkpoc://" 2>&1; echo LAUNCH_RC=$?'
sleep 6

echo
echo "=== app log ==="
R 'cat /var/mobile/LNKPoC.log 2>/dev/null || echo "NO LOG"'

echo
echo "=== crash reports (expect none for LNKPoC) ==="
R 'ls /var/mobile/Library/Logs/CrashReporter/ 2>/dev/null | grep -i lnkpoc || echo "NONE"'
