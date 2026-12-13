#!/bin/bash
# Run WeatherIOS6's built-in autotest with LegacyNetworkKit doing the transport.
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

echo "=== install autotest build ==="
sshpass -p "$PW" scp -O $OPTS "$DEB" root@"$IP":/tmp/weather.deb || exit 1
R 'dpkg -i /tmp/weather.deb 2>&1; rc=$?; rm -f /tmp/weather.deb; su mobile -c /usr/bin/uicache >/dev/null 2>&1; exit $rc'

echo
echo "=== clear state ==="
R 'killall -9 MyWeather 2>/dev/null; rm -f /var/mobile/WeatherIOS6.log; rm -f /var/mobile/Library/Logs/CrashReporter/MyWeather* 2>/dev/null; echo CLEARED'

echo
echo "=== trigger the weather fetch mode and launch ==="
R "printf 'net\n' > /var/mobile/WeatherIOS6_autotest.trigger; chmod 0644 /var/mobile/WeatherIOS6_autotest.trigger; /usr/bin/uiopen 'myweather://' 2>&1; echo LAUNCH_RC=\$?"

echo
echo "=== wait for autotest: DONE ==="
for i in $(seq 1 30); do
    sleep 5
    OUT=$(R 'cat /var/mobile/WeatherIOS6.log 2>/dev/null')
    if echo "$OUT" | grep -q 'autotest: DONE'; then
        echo "  done after $((i * 5))s"
        break
    fi
    echo "  ... $((i * 5))s ($(echo "$OUT" | wc -l) lines)"
done

echo
echo "=== summary lines ==="
R 'cat /var/mobile/WeatherIOS6.log 2>/dev/null' | grep -E 'summary:|autotest: DONE|FAIL|PASS|https'

echo
echo "=== crash reports ==="
R 'ls /var/mobile/Library/Logs/CrashReporter/ 2>/dev/null | grep -i weather || echo NONE'
