#!/bin/bash
# p0_evidence.sh —— 一次性收齐 P0 验收证据。
#
# 收的内容：
#   1) / 与 /var 分区剩余空间（装前基线已由 install.sh 记录）
#   2) App 实体位置 + /Applications 软链 + 桌面图标缓存
#   3) uiopen 经软链拉起 App 的证据（App 自己写的启动日志）
#   4) P0 自测日志全文
#   5) CrashReporter 是否有新增
#
#   PowerShell:
#     $env:DEVICE_IP="<手机IP>"; $env:DEVICE_PW="<root密码>"
#     $env:WSLENV="DEVICE_IP/u:DEVICE_PW/u"
#     wsl -d Ubuntu-26.04-LTS -- bash ".../scripts/p0_evidence.sh"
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
SCHEME=morninghub
LOG=/var/mobile/MorningHub.log
TRIG=/var/mobile/morninghub_autotest.trigger

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p evidence

{
	echo "########## P0 验收证据 $(date -u '+%Y-%m-%dT%H:%M:%SZ') ##########"
	echo
	echo "### 1. 磁盘：/ 与 /var"
	echo "--- df -k / ---"
	R 'df -k /'
	echo "--- df -k /var ---"
	R 'df -k /var'
	echo
	echo "### 2. 安装位置"
	echo "--- /Applications 软链 ---"
	R "ls -ld /Applications/$APP.app"
	echo "--- 软链目标实体 ---"
	R "ls -ld /var/mobile/LegacyApps/$APP.app"
	R "ls -l /var/mobile/LegacyApps/$APP.app"
	echo "--- dpkg 记录 ---"
	R "dpkg -l | grep -i morninghub"
	echo
	echo "### 3. 配置（密钥已脱敏，只看结构）"
	R 'ls -l "/var/mobile/Library/Application Support/MorningHub/config.plist"'
	echo "（config.plist 内容省略，避免泄露密钥；仅确认文件存在即可）"
	echo
	echo "### 4. 二进制体积（设备侧实测）"
	R "ls -l /var/mobile/LegacyApps/$APP.app/$APP"
	# 设备上没有 du，直接取 /var 分区的总量变化来体现体积。
	echo "--- 数据分区占用（/var）---"
	R 'df -k /var'
	echo
	echo "### 5. uiopen 经软链冷启动"
	R "killall -9 $APP 2>/dev/null || true"
	R "rm -f $TRIG"
	R "rm -f $LOG"
	R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"
	sleep 6
	R "cat $LOG 2>/dev/null"
	echo
	echo "### 6. P0 自测日志全文"
	R "cat $LOG 2>/dev/null" > evidence/p0-full.log
	cat evidence/p0-full.log
	echo
	echo "### 7. CrashReporter"
	R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null'
} 2>&1 | tee evidence/p0-report.txt

echo
echo "日报已落 evidence/p0-report.txt 与 evidence/p0-full.log"
