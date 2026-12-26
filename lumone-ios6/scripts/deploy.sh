#!/bin/bash
# Install the newest .deb on the device over SSH, then show before/after space.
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

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

DEB=$(ls -t packages/com.lumone.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "no deb; run build.sh first" >&2; exit 1; }
echo "=== deb: $DEB ==="

echo "=== device ==="
R "uname -a" || exit 1
echo "=== space before ==="
R "df -k / /private/var" || true

echo "=== upload + install ==="
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS "$DEB" root@"$DEVICE_IP":/tmp/lumone.deb || exit 1
R "dpkg -i /tmp/lumone.deb; rc=\$?; rm -f /tmp/lumone.deb; /usr/bin/uicache >/dev/null 2>&1 || true; echo dpkg_rc=\$rc" || true

echo "=== installed packages ==="
R "dpkg -l | grep -E 'lumone'" || true
echo "=== space after ==="
R "df -k / /private/var" || true
echo
echo "If the tweak/SpringBoard hook changes, respring once. P1 has no tweak."
