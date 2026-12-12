#!/bin/bash
# install.sh —— 装机（数据分区）+ 记录 / 分区剩余空间变化。
#
# 目标：证明 MorningHubIOS6 不占系统分区。做法是装前/装后各取一次 df -k /，
# 并把数据分区与软链状态一并打出来。
#
#   PowerShell:
#     $env:DEVICE_IP="<手机IP>"; $env:DEVICE_PW="<root密码>"
#     $env:WSLENV="DEVICE_IP/u:DEVICE_PW/u"
#     wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/MorningHubIOS6/scripts/install.sh"
set -u
cd "$(dirname "$0")/.." || exit 1

# 本地密钥/设备信息（已 gitignore）：存在就载入，环境变量优先覆盖。
if [ -f ".mh_secrets" ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

APP=MorningHubIOS6
DEB=$(ls -t packages/*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "没有 .deb，先 bash scripts/build.sh" >&2; exit 1; }

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p evidence
echo "=== 装前：/ 分区 ==="
R 'df -k /' | tee evidence/df-root-before.txt
echo "=== 装前：/var 分区 ==="
R 'df -k /var' | tee evidence/df-var-before.txt

echo
echo "=== 上传 $(basename "$DEB") ==="
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$DEB" root@"$DEVICE_IP":/tmp/mh.deb || exit 1

echo "=== 安装 ==="
# postinst 里已经做过 uicache，这里不重复。
R 'dpkg -i /tmp/mh.deb; rm -f /tmp/mh.deb'

echo
echo "=== 装后：/ 分区 ==="
R 'df -k /' | tee evidence/df-root-after.txt
echo "=== 装后：/var 分区 ==="
R 'df -k /var' | tee evidence/df-var-after.txt

echo
echo "=== 安装位置与软链 ==="
R "ls -ld /Applications/$APP.app; ls -l /Applications/$APP.app; ls -l /var/mobile/LegacyApps/$APP.app/$APP"
R "dpkg -l | grep -i morninghub"

echo
echo "=== / 分区剩余空间（单位 KB，Available 列）==="
before=$(grep -v Filesystem evidence/df-root-before.txt | awk 'NR==1{print $4}')
after=$(grep -v Filesystem evidence/df-root-after.txt | awk 'NR==1{print $4}')
echo "  装前: ${before} KB"
echo "  装后: ${after} KB"
echo "  差值: $((after - before)) KB（0 或正数表示没有吃掉系统分区）"

echo
echo "=== /var 分区剩余空间 ==="
vbefore=$(grep -v Filesystem evidence/df-var-before.txt | awk 'NR==1{print $4}')
vafter=$(grep -v Filesystem evidence/df-var-after.txt | awk 'NR==1{print $4}')
echo "  装前: ${vbefore} KB"
echo "  装后: ${vafter} KB"
echo "  差值: $((vafter - vbefore)) KB（应为负数，说明装到了数据分区）"
