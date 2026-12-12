"""Validate that every relative markdown link/image target exists on disk.

Only real inline links `](target)` are checked; backtick-quoted filenames and
absolute/http URLs are ignored. Run from the repo root.
"""
from __future__ import annotations

import re
import subprocess
from pathlib import Path

ROOT = Path(r"D:\workspace\agent\ios6")
LINK = re.compile(r"\]\(([^)\s]+)\)")

SKIP_DIRS = {".git", ".theos", "yozora", "node_modules"}


def tracked_markdown() -> list[Path]:
    out = subprocess.run(["git", "ls-files", "*.md"], cwd=ROOT,
                         capture_output=True, text=True, encoding="utf-8")
    return [ROOT / l for l in out.stdout.splitlines() if l.strip()]


def main() -> int:
    bad = 0
    checked = 0
    for md in tracked_markdown():
        if any(p in md.parts for p in SKIP_DIRS):
            continue
        text = md.read_text(encoding="utf-8", errors="replace")
        for m in LINK.finditer(text):
            target = m.group(1)
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            target = target.split("#", 1)[0].strip()
            if not target:
                continue
            checked += 1
            resolved = (md.parent / target).resolve()
            if not resolved.exists():
                print(f"MISSING  {md.relative_to(ROOT)}  ->  {target}")
                bad += 1
    print(f"\nchecked {checked} relative links in tracked markdown, {bad} broken")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
