#!/usr/bin/env bash
# Fast incremental build + binary hot-swap over SSH (does not replace plist/resources).
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
cd "$R"
export THEOS="${THEOS:-/root/theos}"
if [[ -f "$R/.mh_secrets" ]]; then
    # shellcheck disable=SC1091
    source "$R/.mh_secrets"
elif [[ -f "$R/../.mh_secrets" ]]; then
    # shellcheck disable=SC1091
    source "$R/../.mh_secrets"
fi
: "${DEVICE_IP:?DEVICE_IP not set (configure .mh_secrets or export DEVICE_IP)}"
: "${DEVICE_PW:?DEVICE_PW not set (configure .mh_secrets or export DEVICE_PW)}"
AUTOTEST="${ENABLE_AUTOTEST:-1}"

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=25
          -o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1
          -o HostKeyAlgorithms=+ssh-rsa)

mkdir -p "$R/.theos"
make FINALPACKAGE=0 ENABLE_AUTOTEST="$AUTOTEST" > "$R/.theos/dev_build.log" 2>&1 || {
    echo "DEV BUILD FAILED:" >&2
    tail -n 50 "$R/.theos/dev_build.log" >&2
    exit 1
}

BIN=$(ls -t "$R"/.theos/obj/debug/armv7/RetroRadio.app/RetroRadio "$R"/.theos/obj/armv7/RetroRadio.app/RetroRadio 2>/dev/null | head -1)
[[ -n "$BIN" && -f "$BIN" ]] || { echo "FATAL: could not find armv7 RetroRadio binary" >&2; exit 1; }
echo "Hot-swapping $BIN ($(wc -c < "$BIN") bytes)"

sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" 'killall -9 RetroRadio >/dev/null 2>&1 || true'
sshpass -p "$DEVICE_PW" scp -O "${SSH_OPTS[@]}" "$BIN" "root@${DEVICE_IP}:/var/mobile/LegacyApps/RetroRadio.app/RetroRadio"
sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" 'chmod 0755 /var/mobile/LegacyApps/RetroRadio.app/RetroRadio && chown mobile:mobile /var/mobile/LegacyApps/RetroRadio.app/RetroRadio'
echo "Hot-swap complete."
