#!/bin/bash
# Confirm the device is still healthy after the workspace cleanup.
# Self-contained: the old .scratch helpers were removed with the cleanup.
set -u
# 设备凭据从 .mh_secrets（已 gitignore）或环境变量取，不硬编码默认值。
if [ -f .mh_secrets ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>，或写进 .mh_secrets}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>，或写进 .mh_secrets}"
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
