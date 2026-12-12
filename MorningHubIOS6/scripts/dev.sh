#!/bin/bash
# 秒级迭代：增量编译 + 只覆盖可执行文件，跳过 dpkg 和 .deb。
#
# 本项目 App 实体在数据分区：
#   /var/mobile/LegacyApps/MorningHubIOS6.app/MorningHubIOS6
# /Applications/MorningHubIOS6.app 只是指向它的软链，因此这里直接替换数据分区那份，
# 软链无需重建。
#
#   PowerShell:
#     $env:DEVICE_IP="<手机IP>"; $env:DEVICE_PW="<root密码>"
#     $env:WSLENV="DEVICE_IP/u:DEVICE_PW/u:MH_AUTOTEST/u"
#     wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/MorningHubIOS6/scripts/dev.sh"
#
# 重要：热替换只换可执行文件。改了 Resources/Info.plist、图标或新增资源文件，
#       必须回头走 build.sh + 完整 .deb 安装。
set -u
cd "$(dirname "$0")/.." || exit 1

# 本地密钥/设备信息（已 gitignore）：存在就载入，环境变量优先覆盖。
if [ -f ".mh_secrets" ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"

export THEOS="${THEOS:-/root/theos}"
APP=MorningHubIOS6
SCHEME=morninghub
REMOTE_DIR=/var/mobile/LegacyApps/$APP.app
# 与 MHLog.m 的 MHLogPath 保持一致。
LOG=/var/mobile/MorningHub.log

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

EXTRA=""
if [ "${MH_AUTOTEST:-0}" = "1" ]; then
	EXTRA="MH_AUTOTEST=1"
	echo "=== 构建模式：自测包（MH_AUTOTEST=1）==="
fi

mkdir -p .theos
# shellcheck disable=SC2086
make FINALPACKAGE=0 $EXTRA > .theos/dev.log 2>&1 || { tail -30 .theos/dev.log; exit 1; }

# 中间产物路径由 Theos 决定，两种构建写在不同目录且会并存：
#   make clean package FINALPACKAGE=1（完整打包）-> .theos/obj/armv7/X.app
#   make FINALPACKAGE=0（dev 热替换）            -> .theos/obj/debug/armv7/X.app
# 只按固定路径取会拿到旧包，症状是「改了代码真机行为没变」。按 mtime 取最新。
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
    "$APP_BIN" root@"$DEVICE_IP":$REMOTE_DIR/$APP.new || exit 1
R "cd $REMOTE_DIR && mv $APP.new $APP && chmod 0755 $APP && chown mobile:mobile $APP"

# 设备上没有 ps，跑没跑起来只能靠 App 自己写的日志判断。
R "rm -f $LOG"
R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"
sleep 3
R "cat $LOG 2>/dev/null"
