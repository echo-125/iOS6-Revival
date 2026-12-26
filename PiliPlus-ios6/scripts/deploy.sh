#!/bin/bash
# Install the newest full .deb over SSH, refresh SpringBoard icons and restart it.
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

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

DEB=$(ls -t packages/com.piliplus.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "no com.piliplus.ios6_*.deb; run build.sh first" >&2; exit 1; }
echo "=== deb: $DEB ==="
R "uname -a" || exit 1

sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$DEB" root@"$DEVICE_IP":/tmp/PiliPlusIOS6.deb || exit 1
R "dpkg -i /tmp/PiliPlusIOS6.deb; rc=\$?; rm -f /tmp/PiliPlusIOS6.deb; exit \$rc"
rc=$?
if [ $rc -ne 0 ]; then
    echo "dpkg install failed (rc=$rc)" >&2
    exit $rc
fi

# v1.4.1: SpringBoard keys its icon bitmap by the bundle's icon-file list, so a
# reinstall that keeps the same list keeps serving the OLD cached bitmap until
# the cache is rebuilt. Drop this bundle's cache entries, refresh the launch
# services icon cache, then restart SpringBoard so the new glass icon is live
# immediately (no reboot needed).
echo "=== icon cache refresh ==="
R '
set -e
ICONS=/var/mobile/Library/Caches/com.apple.IconsCache
if [ -d "$ICONS" ]; then
  for f in "$ICONS"/com.piliplus.ios6*; do
    [ -e "$f" ] && rm -f "$f" && echo "removed $(basename "$f")"
  done
fi
/usr/bin/uicache >/dev/null 2>&1 || su mobile -c /usr/bin/uicache >/dev/null 2>&1 || true
if [ -x /usr/bin/sbreload ]; then
  /usr/bin/sbreload >/dev/null 2>&1 || true
else
  killall -9 SpringBoard >/dev/null 2>&1 || true
fi
echo "springboard restart requested"
'
echo "=== waiting for SpringBoard to settle ==="
for i in $(seq 1 20); do
    sleep 3
    if R 'launchctl list 2>/dev/null | grep -q com.apple.SpringBoard'; then
        echo "springboard up after ~$((i * 3))s"
        break
    fi
done

echo "=== icon cache state ==="
R 'for f in /var/mobile/Library/Caches/com.apple.IconsCache/com.piliplus.ios6*; do [ -e "$f" ] && ls -l "$f"; done 2>/dev/null || echo "(cache rebuilt lazily on next unlock)"'

R "dpkg -s com.piliplus.ios6"
echo "=== deploy complete; launch with: /usr/bin/uiopen 'piliplus://' ==="