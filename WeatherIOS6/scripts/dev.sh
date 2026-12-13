#!/bin/bash
# 秒级迭代：增量编译 + 只覆盖可执行文件，跳过 dpkg 和 .deb。
# 设备地址从环境变量取，不写死：
#   export DEVICE_IP=192.168.x.x
#   export DEVICE_PW=<root密码>
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/<项目>/scripts/dev.sh"
#
# 重要：热替换只换可执行文件。改了 Resources/Info.plist、图标或新增资源文件，
#       必须回头走 build.sh + 完整 .deb 安装。
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

export THEOS="${THEOS:-/root/theos}"
APP=MyWeather
SCHEME=myweather   # 必须与 Resources/Info.plist 的 CFBundleURLSchemes 一致

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p .theos
# 默认构建不含自测代码；传 AUTOTEST=1 时编入（供 autotest.sh 使用）
AUTOTEST_FLAG=""
if [ "${AUTOTEST:-0}" = "1" ]; then AUTOTEST_FLAG="WIOS6_AUTOTEST=1"; fi
make FINALPACKAGE=0 $AUTOTEST_FLAG > .theos/dev.log 2>&1 || { tail -30 .theos/dev.log; exit 1; }

# 中间产物路径由 Theos 决定。实测本机两种构建各写一处：
#   make clean package FINALPACKAGE=1（完整打包）-> .theos/obj/armv7/X.app
#   make FINALPACKAGE=0（dev 热替换）            -> .theos/obj/debug/armv7/X.app
# 两者会并存，只检查目录存在会被旧包挡住。按 mtime 取最新的 armv7 可执行文件。
APP_BIN=$(find .theos/obj -maxdepth 4 -type f -path '*armv7*' -name "$APP" \
	-exec stat -c '%Y %n' {} + 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
if [ -z "$APP_BIN" ] || [ ! -f "$APP_BIN" ]; then
	echo "找不到 armv7 的 $APP 可执行文件，检查 .theos/obj 结构：" >&2
	find .theos/obj -maxdepth 4 -name '*.app' -type d >&2
	exit 1
fi
echo "热替换源：$APP_BIN"

R "killall -9 $APP 2>/dev/null || true"
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS \
    "$APP_BIN" root@"$DEVICE_IP":/Applications/$APP.app/$APP.new || exit 1
R "cd /Applications/$APP.app && mv $APP.new $APP && chmod 0755 $APP"

# 设备上没有 ps，跑没跑起来只能靠 App 自己写的日志判断。
# 注意日志文件名由 AppDelegate.m 的 kLogPath 决定（项目名 WeatherIOS6），
# 不是可执行名 MyWeather。
LOG=/var/mobile/WeatherIOS6.log
R "rm -f $LOG"
R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"
sleep 3
R "cat $LOG 2>/dev/null"
