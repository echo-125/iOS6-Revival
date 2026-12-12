#!/bin/bash
# Confirm the device is still healthy after the workspace cleanup.
# Self-contained: the old .scratch helpers were removed with the cleanup.
set -u
: "${DEVICE_IP:=192.168.1.101}"
: "${DEVICE_PW:=alpine}"
SSH_OPTS="-oConnectTimeout=20 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

echo "=== installed binary ==="
R "ls -l /var/mobile/LegacyApps/LumoneIOS6.app/LumoneIOS6"
echo "=== package ==="
R "dpkg -l com.lumone.ios6 2>/dev/null | grep lumone"
echo "=== icons ==="
R "ls -l /var/mobile/LegacyApps/LumoneIOS6.app/Icon*.png"
echo "=== tweak ==="
R "ls -l /Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.dylib"
echo "=== recent log ==="
R "cat /var/mobile/lumone_m2.log 2>/dev/null" | grep -E 'launch:|loggedIn=|PROXY listening|root ready|queue: restored'
