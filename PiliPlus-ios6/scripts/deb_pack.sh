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
    for script in preinst postinst prerm postrm; do
        if [[ -f "$staging/DEBIAN/$script" ]]; then
            chmod 0755 "$staging/DEBIAN/$script"
        fi
    done
    # v1.4.3: the real app lives under /var/mobile/LegacyApps, not /Applications.
    # Find every *.app bundle in staging and mark the binary whose name matches the bundle.
    while IFS= read -r -d "" appdir; do
        bin="$appdir/$(basename "$appdir" .app)"
        if [[ -f "$bin" ]]; then
            chmod 0755 "$bin"
        fi
    done < <(find "$staging" -type d -name "*.app" -print0)
    exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
