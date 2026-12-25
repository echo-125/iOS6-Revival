#!/usr/bin/env bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
if [[ -f "$R/.mh_secrets" ]]; then
    # shellcheck disable=SC1091
    source "$R/.mh_secrets"
fi
DEVICE_IP="${DEVICE_IP:-192.168.1.101}"
DEVICE_PW="${DEVICE_PW:-alpine}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=25
          -o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1
          -o HostKeyAlgorithms=+ssh-rsa)

mkdir -p "$R/evidence/M4"
sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" \
    "killall -9 RetroRadio >/dev/null 2>&1 || true; rm -f /var/mobile/retroradio_autotest.trigger /var/mobile/retroradio_shot_*.png /var/mobile/retroradio.log; touch /var/mobile/retroradio.log; chown mobile:mobile /var/mobile/retroradio.log; chmod 0666 /var/mobile/retroradio.log; ls -1 /var/mobile/Library/Logs/CrashReporter" \
    > "$R/evidence/M4/crash_before_release.txt"

sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" \
    "su mobile -c \"uiopen 'retroradio://'\" || uiopen 'retroradio://'"
sleep 4

sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" \
    "cat /var/mobile/retroradio.log" > "$R/evidence/M4/release_launch.log"
sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" \
    "ls -1 /var/mobile/Library/Logs/CrashReporter" > "$R/evidence/M4/crash_after_release.txt"

{
    echo "=== Release CrashReporter diff ==="
    if diff -u "$R/evidence/M4/crash_before_release.txt" "$R/evidence/M4/crash_after_release.txt" | grep '^\+[^+]' | grep -i RetroRadio; then
        echo "NEW CRASH DETECTED"
        exit 1
    else
        echo "NO new RetroRadio crashes."
    fi
} | tee "$R/evidence/M4/crash_check.txt"

echo "=== Release Launch Log ==="
cat "$R/evidence/M4/release_launch.log"
echo "=== Device leftover check ==="
sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" "ls -la /var/mobile/retroradio* 2>&1 || true"
echo "=== Final Package Sizes ==="
ls -lh "$R/packages/"
