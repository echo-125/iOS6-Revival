#!/bin/bash
# Fetch and unpack dependencies into a native ext4 build root (not /mnt/d).
set -euo pipefail

BUILD="$HOME/lnk-build"
SRC="$BUILD/src"

mkdir -p "$SRC"
cd "$SRC"

fetch() {
    local url="$1" out="$2" sha="$3"
    if [ -f "$out" ]; then
        echo "  already have $out"
    else
        echo "  fetching $out"
        curl -fL --retry 3 -m 900 -o "$out" "$url"
    fi
    if [ -n "$sha" ]; then
        local got
        got=$(sha256sum "$out" | awk '{print $1}')
        if [ "$got" != "$sha" ]; then
            echo "  SHA256 MISMATCH for $out" >&2
            echo "    expected $sha" >&2
            echo "    got      $got" >&2
            exit 1
        fi
        echo "  sha256 OK"
    fi
}

echo "=== download ==="
fetch "https://github.com/openssl/openssl/releases/download/openssl-3.5.8/openssl-3.5.8.tar.gz" \
      "openssl-3.5.8.tar.gz" "a8f84a39918ec6415ce765d9b429d313ba97b8143169c172e734b9514464f5b2"
fetch "https://curl.se/download/curl-8.23.0.tar.xz" \
      "curl-8.23.0.tar.xz" "8dadd7d2536a314f982ad05a651b713f426bf7d02cc2c76cffb9796f2218e6c5"
fetch "https://curl.se/ca/cacert.pem" "cacert.pem" ""

echo
echo "=== unpack ==="
if [ ! -d openssl-3.5.8 ]; then
    tar xzf openssl-3.5.8.tar.gz
    echo "  openssl unpacked"
else
    echo "  openssl already unpacked"
fi
if [ ! -d curl-8.23.0 ]; then
    tar xJf curl-8.23.0.tar.xz
    echo "  curl unpacked"
else
    echo "  curl already unpacked"
fi

echo
echo "=== versions ==="
grep -m1 '^#define OPENSSL_VERSION_TEXT' openssl-3.5.8/include/openssl/opensslv.h 2>/dev/null || true
grep -m1 'LIBCURL_VERSION ' curl-8.23.0/include/curl/curlver.h 2>/dev/null || true
echo "  cacert certs: $(grep -c 'BEGIN CERTIFICATE' cacert.pem)"

echo
echo "=== disk used ==="
du -sh "$BUILD" 2>/dev/null
