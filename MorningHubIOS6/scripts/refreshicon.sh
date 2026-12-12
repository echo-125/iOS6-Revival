#!/bin/bash
# 刷新 SpringBoard 图标缓存，让新图标立即显示。
# iOS 6 只跑 uicache 经常不够（图标缓存 iconcache 是二进制的），
# 需要连 iconcache 一起删再 respring。
set -u
: "${DEVICE_IP:?先 export DEVICE_IP}"
: "${DEVICE_PW:?先 export DEVICE_PW}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
  -oKexAlgorithms=+diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa \
  -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

echo "=== 1) 删除 SpringBoard 图标缓存 ==="
R 'rm -f /var/mobile/Library/Caches/com.apple.IconsCache/* \
       /var/mobile/Library/Caches/com.apple.springboard/* \
       /var/mobile/Library/Caches/com.apple.iconcache* 2>/dev/null; echo done'

echo "=== 2) 跑 uicache 重建 ==="
R 'su mobile -c /usr/bin/uicache 2>&1 || /usr/bin/uicache 2>&1 || echo uicache-skip'

echo "=== 3) respring（重启 SpringBoard，不重启设备）==="
R 'killall -9 SpringBoard 2>/dev/null; echo respring-sent'

echo "=== 4) 等待 SpringBoard 起来 ==="
sleep 20
R 'echo alive; ls /Applications/MorningHubIOS6.app/Icon*.png 2>/dev/null | wc -l'
