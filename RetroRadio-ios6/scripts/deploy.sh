#!/usr/bin/env bash
# Deploy newest .deb to jailbroken iPhone 4s over SSH/SCP and record install_check.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
if [[ -f "$R/.mh_secrets" ]]; then
    # shellcheck disable=SC1091
    source "$R/.mh_secrets"
elif [[ -f "$R/../.mh_secrets" ]]; then
    # shellcheck disable=SC1091
    source "$R/../.mh_secrets"
fi
: "${DEVICE_IP:?DEVICE_IP not set (configure .mh_secrets or export DEVICE_IP)}"
: "${DEVICE_PW:?DEVICE_PW not set (configure .mh_secrets or export DEVICE_PW)}"

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=25
          -o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1
          -o HostKeyAlgorithms=+ssh-rsa)

DEB=$(ls -t "$R"/packages/com.example.retroradio_*.deb 2>/dev/null | head -1)
[[ -n "$DEB" ]] || { echo "FATAL: no .deb in packages/" >&2; exit 1; }

echo "=== Deploying $(basename "$DEB") to $DEVICE_IP ==="
sshpass -p "$DEVICE_PW" scp -O "${SSH_OPTS[@]}" "$DEB" "root@${DEVICE_IP}:/var/mobile/retroradio_deploy.deb"

sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" '
    killall -9 RetroRadio >/dev/null 2>&1 || true
    rm -f /var/mobile/retroradio_autotest.trigger
    dpkg -i /var/mobile/retroradio_deploy.deb
    rm -f /var/mobile/retroradio_deploy.deb
    rm -rf /var/mobile/Library/Caches/com.apple.IconsCache/com.example.retroradio* >/dev/null 2>&1 || true
    su mobile -c /usr/bin/uicache >/dev/null 2>&1 || /usr/bin/uicache >/dev/null 2>&1 || true
    echo "--- dpkg ---"
    dpkg -l | grep retroradio || true
    echo "--- symlink & bundle ---"
    ls -ld /Applications/RetroRadio.app
    ls -la /var/mobile/LegacyApps/RetroRadio.app
    echo "--- disk ---"
    df -k / /var
'
