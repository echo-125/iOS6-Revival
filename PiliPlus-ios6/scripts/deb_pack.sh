#!/usr/bin/env bash
# DrvFS permission gate: normalize ownership/modes under fakeroot, then call dm.pl.
set -euo pipefail

if [[ -z "${THEOS:-}" || ! -d "$THEOS" ]]; then
    echo "deb_pack.sh: THEOS is not set or missing (current: '${THEOS:-<empty>}')" >&2
    echo "  export THEOS=/root/theos and retry" >&2
    exit 1
fi
DMPL="$THEOS/vendor/dm.pl/dm.pl"
if [[ ! -f "$DMPL" ]]; then
    echo "deb_pack.sh: missing $DMPL" >&2
    exit 1
fi

args=("$@")
staging=""
for ((i = 0; i < ${#args[@]}; i++)); do
    if [[ "${args[$i]}" == "-b" && $((i + 1)) -lt ${#args[@]} ]]; then
        staging="${args[$((i + 1))]}"
        break
    fi
done

if [[ -z "$staging" || ! -d "$staging" ]]; then
    echo "deb_pack.sh: could not locate staging directory in args: $*" >&2
    exit 1
fi

mkdir -p "$(dirname "${args[${#args[@]}-1]}")"

exec fakeroot -- bash -c '
    set -euo pipefail
    dmpl="$1"
    staging="$2"
    shift 2
    find "$staging" -type d -exec chmod 0755 {} +
    find "$staging" -type f -exec chmod 0644 {} +
    if [[ -f "$staging/DEBIAN/postinst" ]]; then
        chmod 0755 "$staging/DEBIAN/postinst"
    fi
    for exe in "$staging"/Applications/*.app/*; do
        if [[ -f "$exe" && "$(basename "$exe")" == "$(basename "$(dirname "$exe")" .app)" ]]; then
            chmod 0755 "$exe"
        fi
    done
    exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
