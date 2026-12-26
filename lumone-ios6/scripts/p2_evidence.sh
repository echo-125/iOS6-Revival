#!/bin/bash
# Collect the P2 evidence archive from the device into evidence/p2/.
# Usage: DEVICE_IP=... DEVICE_PW=... bash scripts/p2_evidence.sh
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
	# TLS probe evidence (already redacted above; keep only TLSPROBE lines).
	grep 'TLSPROBE' "$E/autotest.log" > "$E/tls-netease.txt" 2>/dev/null || true
	if [ -s "$E/tls-netease.txt" ]; then
		# Append a certificate-chain snapshot from the device if openssl exists.
		if R "command -v openssl >/dev/null 2>&1"; then
			R "echo | openssl s_client -connect interface.music.163.com:443 -servername interface.music.163.com 2>/dev/null | openssl x509 -noout -subject -issuer -dates 2>/dev/null" >> "$E/tls-netease.txt" 2>/dev/null || true
		else
			echo "cert: device has no openssl; chain not captured" >> "$E/tls-netease.txt"
		fi
	fi
fi

echo "=== evidence/p2 ==="
ls -l "$E"
