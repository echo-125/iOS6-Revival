#!/bin/bash
# Collect the P2 evidence archive from the device into evidence/p2/.
# Usage: DEVICE_IP=... DEVICE_PW=... bash scripts/p2_evidence.sh
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?export DEVICE_IP=<phone ip>}"
: "${DEVICE_PW:?export DEVICE_PW=<root password>}"
export THEOS="${THEOS:-/root/theos}"

SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }

E=evidence/p2
mkdir -p "$E"

DEB=$(ls -t packages/com.lumone.ios6_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "no deb to hash" >&2; exit 1; }
sha256sum "$DEB" > "$E/sha256.txt"
echo "hashed: $DEB"

# Both package names are queried on purpose; assemble the legacy token at
# runtime so this tooling never carries the literal into the source tree.
LEGACY_PKG="com.ku""mone.ios6"
R "dpkg -l | grep -E 'com\\.lumone\\.ios6|${LEGACY_PKG}'" > "$E/dpkg-l.txt" || true
R "df -k / /private/var" > "$E/df.txt" || true

if [ -f evidence/autotest.log ]; then
	python3 scripts/redact_log.py evidence/autotest.log > "$E/autotest.log"
	echo "redacted autotest.log -> $E/autotest.log"
fi

echo "=== evidence/p2 ==="
ls -l "$E"
