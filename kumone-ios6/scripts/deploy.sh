#!/bin/bash
# Deploy KumoneIOS6 .deb (App + KumoneAlarmHook.dylib) to a jailbroken iPhone 4s via SSH.
# Usage:
#   export DEVICE_IP=192.168.1.x
#   export DEVICE_PW=<root密码>
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/kumone-ios6/scripts/deploy.sh"
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
RSH() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

DEB=$(ls -t "$R"/packages/com.kumone.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "未找到 .deb，请先执行 scripts/build.sh" >&2; exit 1; }

echo "=== check device ($DEVICE_IP) ==="
RSH 'uname -a' || exit 1

echo "=== upload $(basename "$DEB") ==="
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$DEB" root@"$DEVICE_IP":/tmp/kumone.deb || exit 1

echo "=== install .deb & refresh uicache ==="
RSH 'dpkg -i /tmp/kumone.deb 2>&1; rc=$?; rm -f /tmp/kumone.deb; su mobile -c /usr/bin/uicache 2>&1; exit $rc' || exit 1

echo "=== installed status ==="
RSH 'dpkg -l 2>/dev/null | grep -a com.kumone.ios6; ls -l /Library/MobileSubstrate/DynamicLibraries/KumoneAlarmHook.*'
echo
echo "提示：首次安装或更新 KumoneAlarmHook.dylib 后，请执行一次 Respring 使 MobileSubstrate 加载插件。"
echo "      若紧接着测试音频播放，Respring 后建议等待约 20 秒并执行 killall -9 'Music~iphone'。"
