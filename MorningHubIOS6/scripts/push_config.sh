#!/bin/bash
# push_config.sh —— 零手敲配置：把宿主环境变量写进设备的 config.plist。
#
# 用法（PowerShell 侧，密钥不落在命令行上）：
#   $env:MH_BASE_URL="https://<你的后端域名>"
#   $env:MH_API_KEY="<你的 key>"
#   $env:WSLENV="MH_BASE_URL/u:MH_API_KEY/u:MH_MONITOR_INTERVAL/u:DEVICE_IP/u:DEVICE_PW/u"
#   wsl -d Ubuntu-26.04-LTS -- bash /mnt/d/workspace/agent/ios6/MorningHubIOS6/scripts/push_config.sh
#
# 所有真实值（域名 / 密钥 / 设备密码）都**不写进这个脚本**：
#   来源优先级：环境变量 > 项目根 .mh_secrets（本地文件，已 gitignore）。
# 本机真实值见 AGENT.md §19（该文件不入版本库）。
set -u
cd "$(dirname "$0")/.." || exit 1

# 先从 .mh_secrets 载入本地值（如果存在），环境变量优先覆盖。
if [ -f ".mh_secrets" ]; then
	# shellcheck disable=SC1091
	. ./.mh_secrets
fi

: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>（PowerShell 里需要 WSLENV 透传）}"
DEVICE_PW="${DEVICE_PW:?先 export DEVICE_PW=<root密码>，或写进 .mh_secrets}"
# 没有默认域名：必须显式提供，避免把域名硬编码进版本库。
: "${MH_BASE_URL:?先 export MH_BASE_URL=https://<你的后端域名>，或写进 .mh_secrets}"
BASE_URL="$MH_BASE_URL"
MONITOR_INTERVAL="${MH_MONITOR_INTERVAL:-30}"

API_KEY="${MH_API_KEY:-}"
if [ -z "$API_KEY" ]; then
	echo "push_config.sh: 缺少 API Key" >&2
	echo "  PowerShell: \$env:MH_API_KEY=\"<key>\"; \$env:WSLENV=\"MH_API_KEY/u\"  然后重跑" >&2
	echo "  或在本目录建 .mh_secrets（已 gitignore），内容：MH_API_KEY=<key>" >&2
	exit 1
fi

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

CONFIG_DIR='/var/mobile/Library/Application Support/MorningHub'
CONFIG_PATH="$CONFIG_DIR/config.plist"

# plist 在本机生成（设备上没有 plutil / defaults，写不了二进制 plist）。
# 先写到工作区内的临时目录，再 scp 上去；不在设备上做任何拼装。
TMPDIR_LOCAL="$(pwd)/.theos/config_push"
rm -rf "$TMPDIR_LOCAL"
mkdir -p "$TMPDIR_LOCAL"

python3 - "$TMPDIR_LOCAL/config.plist" "$BASE_URL" "$API_KEY" "$MONITOR_INTERVAL" <<'PY'
import plistlib, sys
path, base, key, interval = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
data = {
    "baseURL": base,
    "apiKey": key,
    "monitorIntervalSec": interval,
    "alarmConfig": {
        "enabled": False,
        "hour": 7,
        "minute": 0,
        "weekdays": [1, 2, 3, 4, 5],
        "fadeIn": True,
    },
}
with open(path, "wb") as fh:
    plistlib.dump(data, fh, fmt=plistlib.FMT_XML)
print("generated:", path)
PY

R "mkdir -p '$CONFIG_DIR'"
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS \
	"$TMPDIR_LOCAL/config.plist" root@"$DEVICE_IP:/tmp/mh_config.plist" || exit 1
R "cp /tmp/mh_config.plist '$CONFIG_PATH' && rm -f /tmp/mh_config.plist && \
   chmod 0600 '$CONFIG_PATH' && chown mobile:mobile '$CONFIG_PATH' && \
   mkdir -p /var/mobile/Library/Caches/MorningHub/audio && \
   chown -R mobile:mobile /var/mobile/Library/Caches/MorningHub && \
   ls -l '$CONFIG_PATH'"

rm -rf "$TMPDIR_LOCAL"
echo "配置已写入设备：$CONFIG_PATH（baseURL=$BASE_URL，apiKey=${API_KEY:0:4}…）"
