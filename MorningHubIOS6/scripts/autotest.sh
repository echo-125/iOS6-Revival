#!/bin/bash
# 真机自测驱动：写 trigger → uiopen 拉起 → 轮询日志等 autotest: DONE。
# 设备上没有 XCUITest / instruments，唯一可行的做法是让 App 自己当测试跑者。
#
#   PowerShell:
#     $env:DEVICE_IP="<手机IP>"; $env:DEVICE_PW="<root密码>"
#     $env:WSLENV="DEVICE_IP/u:DEVICE_PW/u"
#     wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/MorningHubIOS6/scripts/autotest.sh" p0
set -u
cd "$(dirname "$0")/.." || exit 1

# 本地密钥/设备信息（已 gitignore）：存在就载入，环境变量优先覆盖。
if [ -f ".mh_secrets" ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

MODE="${1:-p0}"
APP=MorningHubIOS6
SCHEME=morninghub
# 日志路径必须与 MHLog.m 里的 MHLogPath 一致，否则轮询永远读不到结果。
LOG=/var/mobile/MorningHub.log
TRIG=/var/mobile/morninghub_autotest.trigger
MAX_WAIT="${AUTOTEST_MAX_WAIT:-180}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p evidence
# 记录跑之前的崩溃日志清单，用来判断有没有新增。
R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-before.txt

R "killall -9 $APP 2>/dev/null || true"
R "rm -f $LOG; printf '%s\n' '$MODE' > $TRIG; chmod 0644 $TRIG"
R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"

echo "=== 等待 autotest: DONE（最多 ${MAX_WAIT}s）==="
elapsed=0
while [ "$elapsed" -lt "$MAX_WAIT" ]; do
	sleep 4
	elapsed=$((elapsed + 4))
	R "cat $LOG 2>/dev/null" > evidence/autotest.log
	if grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null; then
		break
	fi
	printf '.'
done
echo

R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-after.txt

# 设备上不做管道过滤，全部整文件 cat 回宿主再处理。
echo "=== 断言 ==="
grep -E '^(PASS|FAIL) |summary:' evidence/autotest.log | tail -40 || echo "（没有断言行）"
echo
echo "=== 崩溃日志新增 ==="
new_crash=$(grep -v -F -x -f evidence/crash-before.txt evidence/crash-after.txt 2>/dev/null | grep -i "$APP" || true)
if [ -n "$new_crash" ]; then
	echo "有新增，去查 /var/mobile/Library/Logs/CrashReporter："
	echo "$new_crash"
else
	echo "无新增"
fi

if grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null \
   && grep -q 'failures=0' evidence/autotest.log 2>/dev/null; then
	echo
	echo "=== 结果：通过 ==="
	R "rm -f $TRIG"
	exit 0
fi
echo
echo "=== 结果：失败或未完成（日志留在 evidence/autotest.log）==="
exit 1
