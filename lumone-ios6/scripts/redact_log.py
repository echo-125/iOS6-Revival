#!/usr/bin/env python3
"""Redact secrets from a device autotest log before it enters the repo.

Masks: eapi params, cookie values (MUSIC_* / __csrf / NMTID), token/sign/auth
query values, and any long hex/opaque token. Never prints the original.
"""
import re
import sys

COOKIE_NAMES = [
    "MUSIC_U", "__csrf", "NMTID", "MUSIC_A_T", "MUSIC_R_T", "MUSIC_R_U",
    "MUSIC_A", "MUSIC_R", "__remember_me",
]


def redact(text: str) -> str:
    for name in COOKIE_NAMES:
        text = re.sub(r"(" + re.escape(name) + r")=[^;,\s]+",
                      r"\1=***REDACTED***", text)
    text = re.sub(r"params=[0-9A-Fa-f]{16,}", "params=***REDACTED***", text)
    text = re.sub(r"(?i)\b(token|sign|auth|expires?|key)=([^&\s;]+)",
                  r"\1=***REDACTED***", text)
    # Long hex / opaque blobs (device ids, ciphertext, cookies) -> redacted.
    text = re.sub(r"\b[A-Fa-f0-9]{40,}\b", "***REDACTED***", text)
    return text


def main() -> int:
    if len(sys.argv) != 2:
        sys.stderr.write("usage: redact_log.py <logfile>\n")
        return 2
    with open(sys.argv[1], "r", errors="replace") as fh:
        sys.stdout.write(redact(fh.read()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
