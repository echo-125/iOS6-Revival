#!/bin/bash
# Install the newest full .deb over SSH and refresh SpringBoard icons.
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?export DEVICE_IP=<phone ip>}"
: "${DEVICE_PW:?export DEVICE_PW=<root password>}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

DEB=$(ls -t packages/com.piliplus.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "no com.piliplus.ios6_*.deb; run build.sh first" >&2; exit 1; }
echo "=== deb: $DEB ==="
R "uname -a" || exit 1

sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$DEB" root@"$DEVICE_IP":/tmp/PiliPlusIOS6.deb || exit 1
R "dpkg -i /tmp/PiliPlusIOS6.deb; rc=\$?; rm -f /tmp/PiliPlusIOS6.deb; su mobile -c /usr/bin/uicache >/dev/null 2>&1 || /usr/bin/uicache >/dev/null 2>&1 || true; exit \$rc"
rc=$?
if [ $rc -ne 0 ]; then
    echo "dpkg install failed (rc=$rc)" >&2
    exit $rc
fi

R "dpkg -s com.piliplus.ios6"
echo "=== deploy complete; launch with: /usr/bin/uiopen 'piliplus://' ==="
