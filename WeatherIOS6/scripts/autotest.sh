#!/bin/bash
# 真机自测驱动：写 trigger → uiopen 拉起 → 轮询日志等 autotest: DONE。
# 设备上没有 XCUITest / instruments，唯一可行的做法是让 App 自己当测试跑者（AGENT.md §6）。
#
#   export DEVICE_IP=192.168.x.x
#   export DEVICE_PW=<root密码>
#   注意：需先 AUTOTEST=1 bash scripts/dev.sh 部署带自测代码的二进制，
#   否则默认包里自测触发器被编译器剔除，本脚本会一直等不到 DONE。
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/<项目>/scripts/autotest.sh" ui
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

MODE="${1:-ui}"
APP=MyWeather
SCHEME=myweather   # 必须与 Resources/Info.plist 的 CFBundleURLSchemes 一致
# AppDelegate.m 里 kLogPath / kTriggerPath 用的都是项目名 WeatherIOS6，
# 不是可执行名 MyWeather——这里必须保持一致，否则脚本读不到 App 的输出。
LOG=/var/mobile/WeatherIOS6.log
TRIG=/var/mobile/WeatherIOS6_autotest.trigger
MAX_WAIT="${AUTOTEST_MAX_WAIT:-120}"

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

# 无论成败都清掉 trigger：App 侧读到后也会立即删除，这里再兜一次底，
# 避免失败后残留的 trigger 让后续每次启动都反复跑测试。
R "rm -f $TRIG"
if grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null \
   && grep -q 'failures=0' evidence/autotest.log 2>/dev/null; then
	echo
	echo "=== 结果：通过 ==="
	exit 0
fi
echo
echo "=== 结果：失败或未完成（日志留在 evidence/autotest.log）==="
exit 1
