#!/bin/bash
# 拉回真机截图。用法：bash scripts/pull_screens.sh [起始编号] [结束编号]
# 例：bash scripts/pull_screens.sh 0181 0192
#
# 注意：设备上的编号是 IMG_0187.PNG 这种四位补零格式。
# bash 会把 0187 当**八进制**解析（08/09 直接报 invalid octal number），
# 所以这里用 10# 前缀强制十进制，绝不直接对带前导零的串做算术。
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

FROM="${1:-0181}"
TO="${2:-0199}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"

mkdir -p evidence/screens2

# 10# 前缀：强制按十进制解析，避免 0187 被当成八进制。
from=$((10#$FROM))
to=$((10#$TO))

n=$from
while [ "$n" -le "$to" ]; do
	num=$(printf '%04d' "$n")
	sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS \
		root@"$DEVICE_IP":/var/mobile/Media/DCIM/100APPLE/IMG_$num.PNG \
		evidence/screens2/ 2>/dev/null || echo "跳过 IMG_$num"
	n=$((n + 1))
done

echo "=== evidence/screens2/ ==="
ls -lt evidence/screens2/
