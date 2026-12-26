#!/usr/bin/env bash
# Host-side autotest driver: write trigger, launch via uiopen, poll log until DONE.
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

MODE="${1:-smoke}"
TIMEOUT_SEC="${2:-180}"
OUT_DIR="${3:-$R/.theos/last_autotest}"
mkdir -p "$OUT_DIR"

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=25
          -o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1
          -o HostKeyAlgorithms=+ssh-rsa)

ssh_run() {
    sshpass -p "$DEVICE_PW" ssh "${SSH_OPTS[@]}" "root@${DEVICE_IP}" "$1"
}

echo "=== Running autotest mode=$MODE (timeout=${TIMEOUT_SEC}s) ==="
# Snapshot CrashReporter before test
ssh_run 'ls -1 /var/mobile/Library/Logs/CrashReporter' > "$OUT_DIR/crash_before.txt" || true

# Stop Music~iphone before audio tests; NEVER kill SpringBoard
ssh_run "killall -9 RetroRadio >/dev/null 2>&1 || true; killall -9 'Music~iphone' >/dev/null 2>&1 || true; rm -f /var/mobile/retroradio.log /var/mobile/retroradio_shot_*.png; touch /var/mobile/retroradio.log; chown mobile:mobile /var/mobile/retroradio.log; chmod 0666 /var/mobile/retroradio.log; printf '%s\n' '$MODE' > /var/mobile/retroradio_autotest.trigger; chmod 0666 /var/mobile/retroradio_autotest.trigger; chown mobile:mobile /var/mobile/retroradio_autotest.trigger"

# Launch app via URL scheme
ssh_run "su mobile -c \"uiopen 'retroradio://'\"" || ssh_run "uiopen 'retroradio://'"

START_TS=$(date +%s)
DONE=0
while true; do
    sleep 4
    ssh_run 'cat /var/mobile/retroradio.log 2>/dev/null || true' > "$OUT_DIR/autotest.log" || true
    if grep -q 'autotest: DONE' "$OUT_DIR/autotest.log"; then
        DONE=1
        break
    fi
    NOW=$(date +%s)
    ELAPSED=$((NOW - START_TS))
    if [[ "$ELAPSED" -ge "$TIMEOUT_SEC" ]]; then
        echo "TIMEOUT waiting for autotest: DONE after ${ELAPSED}s" >&2
        break
    fi
    # Re-nudge progress message every ~16s
    if [[ $((ELAPSED % 16)) -lt 4 ]]; then
        LAST_LINE=$(grep -v '^$' "$OUT_DIR/autotest.log" | tail -n 1 || true)
        echo "  [${ELAPSED}s] $LAST_LINE"
    fi
done

# Snapshot CrashReporter after test and diff
ssh_run 'ls -1 /var/mobile/Library/Logs/CrashReporter' > "$OUT_DIR/crash_after.txt" || true
echo "=== CrashReporter diff (before -> after) ===" > "$OUT_DIR/crash_check.txt"
NEW_CRASH=$(diff -u "$OUT_DIR/crash_before.txt" "$OUT_DIR/crash_after.txt" | grep '^\+[^+]' | grep -i 'RetroRadio' || true)
if [[ -n "$NEW_CRASH" ]]; then
    echo "NEW RETRORADIO CRASHES DETECTED:" >> "$OUT_DIR/crash_check.txt"
    echo "$NEW_CRASH" >> "$OUT_DIR/crash_check.txt"
else
    echo "NO new RetroRadio crashes." >> "$OUT_DIR/crash_check.txt"
fi
diff -u "$OUT_DIR/crash_before.txt" "$OUT_DIR/crash_after.txt" >> "$OUT_DIR/crash_check.txt" || true

# Pull screenshots if any exist
SHOTS=$(ssh_run 'ls -1 /var/mobile/retroradio_shot_*.png 2>/dev/null || true' | tr -d '\r')
if [[ -n "$SHOTS" ]]; then
    mkdir -p "$OUT_DIR/screenshots"
    while IFS= read -r sp; do
        [[ -z "$sp" ]] && continue
        bn=$(basename "$sp")
        sshpass -p "$DEVICE_PW" scp -O "${SSH_OPTS[@]}" "root@${DEVICE_IP}:${sp}" "$OUT_DIR/screenshots/${bn}" || true
        echo "  pulled screenshot: $OUT_DIR/screenshots/${bn}"
    done <<< "$SHOTS"
fi

echo "--- autotest.log summary ---"
grep -E '^(.*)(PASS |FAIL |=== SUMMARY ===|autotest: DONE|RSS)' "$OUT_DIR/autotest.log" | tail -n 40 || true
cat "$OUT_DIR/crash_check.txt"

if [[ "$DONE" -ne 1 ]]; then
    echo "AUTOTEST INCOMPLETE (no DONE marker)" >&2
    exit 1
fi
if grep -q 'FAIL ' "$OUT_DIR/autotest.log" || ! grep -q 'failures=0' "$OUT_DIR/autotest.log"; then
    echo "AUTOTEST FAILED!" >&2
    exit 1
fi
if [[ -n "$NEW_CRASH" ]]; then
    echo "AUTOTEST FAILED DUE TO NEW CRASH!" >&2
    exit 1
fi
echo "=== AUTOTEST PASSED ($MODE) ==="
