#!/bin/bash
# Deploy WeatherIOS6 with LegacyNetworkKit and verify HTTPS works on device.
set -u
# 设备凭据从 .mh_secrets（已 gitignore）或环境变量取，不硬编码。
if [ -f .mh_secrets ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>，或写进 .mh_secrets}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>，或写进 .mh_secrets}"
PW="$DEVICE_PW"
IP="$DEVICE_IP"
OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$PW" ssh $OPTS root@"$IP" "$1"; }
DEB=/mnt/d/workspace/agent/ios6/WeatherIOS6/packages/com.you.myweather_0.0.1_iphoneos-arm.deb

echo "=== deb size ==="
ls -l "$DEB" 2>/dev/null || { echo "no deb"; exit 1; }

echo
echo "=== space before ==="
R 'df -k /'

echo
echo "=== stop app, clear logs ==="
R 'killall -9 MyWeather 2>/dev/null; rm -f /var/mobile/WeatherIOS6.log; rm -f /var/mobile/Library/Logs/CrashReporter/MyWeather* 2>/dev/null; echo CLEARED'

echo
echo "=== upload and install ==="
sshpass -p "$PW" scp -O $OPTS "$DEB" root@"$IP":/tmp/weather.deb || exit 1
R 'dpkg -i /tmp/weather.deb 2>&1; rc=$?; rm -f /tmp/weather.deb; su mobile -c /usr/bin/uicache >/dev/null 2>&1; exit $rc'

echo
echo "=== ca bundle present? ==="
R 'ls -l /Applications/MyWeather.app/ca-bundle.crt 2>&1'

echo
echo "=== space after ==="
R 'df -k /'

echo
echo "=== launch ==="
R "printf 'ui\n' > /var/mobile/MyWeather_autotest.trigger; /usr/bin/uiopen 'myweather://' 2>&1; echo LAUNCH_RC=\$?"
sleep 12

echo
echo "=== app log ==="
R 'cat /var/mobile/WeatherIOS6.log 2>/dev/null | head -40 || echo "NO LOG"'

echo
echo "=== crashes ==="
R 'ls /var/mobile/Library/Logs/CrashReporter/ 2>/dev/null | grep -i weather || echo NONE'
