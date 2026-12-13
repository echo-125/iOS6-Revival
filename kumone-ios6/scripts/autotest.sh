#!/bin/bash
# 真机自测驱动：需先用 ENABLE_AUTOTEST=1 编译并安装后运行。
# 用法：
#   export DEVICE_IP=192.168.1.x
#   export DEVICE_PW=<root密码>
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/kumone-ios6/scripts/autotest.sh" v131
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

MODE="${1:-v131}"
APP=KumoneIOS6
LOG=/var/mobile/kumone_m2.log
TRIG=/var/mobile/km_autotest.trigge
MAX_WAIT="${AUTOTEST_MAX_WAIT:-180}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
RSH() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p "$R/evidence"
RSH 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > "$R/evidence/crash-before.txt"

RSH "killall -9 $APP 'Music~iphone' 2>/dev/null || true"
RSH "rm -f $LOG; printf '%s\n' '$MODE' > $TRIG; chmod 0644 $TRIG"
RSH "/usr/bin/uiopen 'kumone://$MODE' 2>&1 || true"

echo "=== 等待 autotest: DONE（mode=$MODE，最多 ${MAX_WAIT}s）==="
elapsed=0
while [ "$elapsed" -lt "$MAX_WAIT" ]; do
	sleep 4
	elapsed=$((elapsed + 4))
	RSH "cat $LOG 2>/dev/null" > "$R/evidence/autotest.log"
	if grep -q 'autotest: DONE' "$R/evidence/autotest.log" 2>/dev/null; then
		break
	fi
	printf '.'
done
echo

RSH 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > "$R/evidence/crash-after.txt"

echo "=== 断言 ==="
grep -E '^(PASS|FAIL) |summary:' "$R/evidence/autotest.log" | tail -40 || echo "（没有断言行）"
echo
echo "=== 崩溃日志新增 ==="
new_crash=$(grep -v -F -x -f "$R/evidence/crash-before.txt" "$R/evidence/crash-after.txt" 2>/dev/null | grep -i "$APP" || true)
if [ -n "$new_crash" ]; then
	echo "有新增崩溃日志："
	echo "$new_crash"
else
	echo "无新增"
fi

if grep -q 'autotest: DONE' "$R/evidence/autotest.log" 2>/dev/null \
   && grep -q 'failures=0' "$R/evidence/autotest.log" 2>/dev/null; then
	echo
	echo "=== 结果：通过 ==="
	RSH "rm -f $TRIG"
	exit 0
fi
echo
echo "=== 结果：失败或未完成（详见 evidence/autotest.log）==="
exit 1
