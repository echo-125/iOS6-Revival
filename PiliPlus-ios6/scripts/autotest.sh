#!/bin/bash
# Host-side autotest driver: write trigger, launch piliplus://, poll log, compare crashes.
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

MODE="${1:-ui}"
APP=PiliPlusIOS6
SCHEME=piliplus
LOG=/var/mobile/PiliPlusIOS6.log
TRIG=/var/mobile/piliplus_autotest.trigger
RESULT=/var/mobile/PiliPlusIOS6.autotest.result
MAX_WAIT="${AUTOTEST_MAX_WAIT:-600}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p evidence
R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-before.txt

R "killall -9 $APP 2>/dev/null || true"
R "rm -f $LOG $RESULT; printf '%s\n' '$MODE' > $TRIG; chmod 0644 $TRIG"
R "/usr/bin/uiopen '$SCHEME://' 2>&1 || true"

echo "=== waiting for autotest: DONE (max ${MAX_WAIT}s) ==="
elapsed=0
while [ "$elapsed" -lt "$MAX_WAIT" ]; do
    sleep 4
    elapsed=$((elapsed + 4))
    R "cat $LOG 2>/dev/null" > evidence/autotest.log
    R "cat $RESULT 2>/dev/null" > evidence/autotest.result
    if grep -q 'autotest: DONE' evidence/autotest.result 2>/dev/null \
       || grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null; then
        break
    fi
    printf '.'
done
echo

R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-after.txt

echo "=== assertions ==="
grep -E '^(PASS|FAIL) |summary:' evidence/autotest.log | tail -40 || echo "(no assertion lines)"
echo
echo "=== new CrashReporter entries ==="
new_crash=$(grep -v -F -x -f evidence/crash-before.txt evidence/crash-after.txt 2>/dev/null | grep -i "$APP" || true)
if [ -n "$new_crash" ]; then
    echo "$new_crash"
else
    echo "none"
fi

pass=0
if grep -Eq 'summary: checks=[0-9]+ failures=0' evidence/autotest.result 2>/dev/null \
   && grep -q 'autotest: DONE' evidence/autotest.result 2>/dev/null; then
    pass=1
elif grep -Eq 'summary: checks=[0-9]+ failures=0' evidence/autotest.log 2>/dev/null \
   && grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null; then
    pass=1
fi
if [ "$pass" -eq 1 ]; then
    echo "=== RESULT: PASS ==="
    R "rm -f $TRIG"
    exit 0
fi
echo "=== RESULT: FAIL or incomplete (see evidence/autotest.log) ==="
exit 1
