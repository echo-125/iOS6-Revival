#!/bin/bash
# Incremental hot-swap of the armv7 executable. Resources/plist changes need deploy.sh.
set -u
cd "$(dirname "$0")/.." || exit 1
if [ -z "${DEVICE_IP:-}" ] || [ -z "${DEVICE_PW:-}" ]; then
    for _sf in "./.mh_secrets" "../.mh_secrets"; do
        if [ -f "$_sf" ]; then
            _env_ip="${DEVICE_IP:-}"; _env_pw="${DEVICE_PW:-}"
            # shellcheck disable=SC1090
            . "$_sf"
            [ -n "$_env_ip" ] && DEVICE_IP="$_env_ip"
            [ -n "$_env_pw" ] && DEVICE_PW="$_env_pw"
            break
        fi
    done
fi
: "${DEVICE_IP:?DEVICE_IP not set (configure .mh_secrets or export DEVICE_IP=<phone ip>)}"
: "${DEVICE_PW:?DEVICE_PW not set (configure .mh_secrets or export DEVICE_PW=<root password>)}"

export THEOS="${THEOS:-/root/theos}"
APP=PiliPlusIOS6
SCHEME=piliplus
ENABLE_AUTOTEST="${ENABLE_AUTOTEST:-0}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p .theos
make FINALPACKAGE=0 ENABLE_AUTOTEST="$ENABLE_AUTOTEST" > .theos/dev.log 2>&1 || { tail -40 .theos/dev.log; exit 1; }

APP_BIN=$(find .theos/obj -maxdepth 4 -type f -path '*armv7*' -name "$APP" -exec stat -c '%Y %n' {} + 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
if [ -z "$APP_BIN" ] || [ ! -f "$APP_BIN" ]; then
    echo "cannot find armv7 $APP executable under .theos/obj" >&2
    find .theos/obj -maxdepth 4 -name '*.app' -type d >&2
    exit 1
fi
echo "hot-swap source: $APP_BIN"

R "killall -9 $APP 2>/dev/null || true"
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$APP_BIN" root@"$DEVICE_IP":/Applications/$APP.app/$APP.new || exit 1
R "cd /Applications/$APP.app && mv $APP.new $APP && chmod 0755 $APP"
R "rm -f /var/mobile/$APP.log"
R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"
sleep 3
R "cat /var/mobile/$APP.log 2>/dev/null"
