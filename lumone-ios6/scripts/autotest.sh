#!/bin/bash
# Drive the on-device P1 self-test: write the trigger, uiopen lmone://, poll the log.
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

MODE="${1:-p1}"
APP=LumoneIOS6
SCHEME=lmone
LOG=/var/mobile/lumone_m2.log
TRIG=/var/mobile/lumone_autotest.trigger
MAX_WAIT="${AUTOTEST_MAX_WAIT:-240}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

mkdir -p evidence
R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-before.txt

R "killall -9 $APP 2>/dev/null || true"
R "rm -f $LOG; printf '%s\n' '$MODE' > $TRIG; chmod 0644 $TRIG"
R "/usr/bin/uiopen '$SCHEME://$MODE' 2>&1 || true"

echo "=== waiting for autotest: DONE (max ${MAX_WAIT}s) ==="
elapsed=0
while [ "$elapsed" -lt "$MAX_WAIT" ]; do
	sleep 5
	elapsed=$((elapsed + 5))
	R "cat $LOG 2>/dev/null" > evidence/autotest.log
	if grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null; then break; fi
	printf '.'
done
echo

R 'ls -1 /var/mobile/Library/Logs/CrashReporter 2>/dev/null' > evidence/crash-after.txt

echo "=== assertions ==="
grep -E '^(PASS|FAIL) |summary:' evidence/autotest.log | tail -60 || echo "(no assertion lines)"
echo
echo "=== new crash logs ==="
new_crash=$(grep -v -F -x -f evidence/crash-before.txt evidence/crash-after.txt 2>/dev/null | grep -i "$APP" || true)
if [ -n "$new_crash" ]; then echo "$new_crash"; else echo "none"; fi

if grep -q 'autotest: DONE' evidence/autotest.log 2>/dev/null \
   && grep -q 'failures=0' evidence/autotest.log 2>/dev/null; then
	echo "=== RESULT: PASS ==="
	R "rm -f $TRIG"
	exit 0
fi
echo "=== RESULT: FAIL / incomplete (see evidence/autotest.log) ==="
exit 1
