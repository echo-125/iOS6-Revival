"""Compare the local repo against origin/main and write a readable report.

Read-only: runs only `git ls-tree` / `git diff` / `git rev-list`.
"""
from __future__ import annotations

import subprocess
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(r"D:\workspace\agent\ios6")


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True,
                          text=True, encoding="utf-8", errors="replace").stdout


def tree(rev: str) -> list[str]:
    return [l for l in git("ls-tree", "-r", "--name-only", rev).splitlines() if l.strip()]


def main() -> int:
    remote_files = tree("origin/main")
    local_files = tree("HEAD")

    remote_set, local_set = set(remote_files), set(local_files)

    ahead = git("rev-list", "--count", "origin/main..HEAD").strip()
    behind = git("rev-list", "--count", "HEAD..origin/main").strip()
    remote_head = git("log", "origin/main", "-n", "1", "--oneline").strip()
    local_head = git("log", "HEAD", "-n", "1", "--oneline").strip()

    print("=" * 78)
    print("远程仓库 origin/main vs 本地 HEAD")
    print("=" * 78)
    print(f"远程 HEAD : {remote_head}")
    print(f"本地 HEAD : {local_head}")
    print(f"提交差异  : 本地领先 {ahead} 个提交，落后 {behind} 个")
    print(f"文件数    : 远程 {len(remote_files)}  /  本地 {len(local_files)}")
    print()

    # Remote tree grouped by top-level directory.
    print("-" * 78)
    print("一、远程仓库文件目录（origin/main，414 个文件）")
    print("-" * 78)
    groups: dict[str, int] = Counter()
    for f in remote_files:
        parts = f.split("/")
        key = "/".join(parts[:2]) if len(parts) >= 2 else parts[0]
        groups[key] += 1
    # Collapse deep dirs into their top-level project for readability.
    top = defaultdict(int)
    for f in remote_files:
        top[f.split("/")[0]] += 1
    for name, n in sorted(top.items(), key=lambda kv: -kv[1]):
        print(f"  {name:<28} {n:>4} 个文件")
        subs = sorted({"/".join(f.split("/")[:2]) for f in remote_files
                       if f.startswith(name + "/") and f.count("/") >= 1})
        if len(subs) <= 8 and name not in ("LegacyNetworkKit",):
            for s in subs:
                c = sum(1 for f in remote_files if f.startswith(s + "/"))
                if c:
                    print(f"      └─ {s.split('/')[-1]:<22} {c:>4}")
    print()

    print("-" * 78)
    print("二、差异摘要（远程 → 本地）")
    print("-" * 78)
    added = sorted(local_set - remote_set)
    removed = sorted(remote_set - local_set)
    common = sorted(remote_set & local_set)

    # `git diff --name-only` lists every path whose content differs, including
    # files that only exist on one side. Intersect with the common set, or a
    # wholly-new project directory gets misreported as "modified".
    modified = []
    if common:
        out = git("diff", "--name-only", "origin/main", "HEAD")
        common_set = set(common)
        modified = sorted(l for l in out.splitlines()
                          if l.strip() and l.strip() in common_set)

    print(f"  新增 {len(added)}   删除 {len(removed)}   修改 {len(modified)}   "
          f"未变 {len(common) - len(modified)}")
    print()

    def by_top(files: list[str]) -> list[tuple[str, int]]:
        c = Counter(f.split("/")[0] for f in files)
        return sorted(c.items(), key=lambda kv: -kv[1])

    print("  新增文件按顶层目录：")
    for name, n in by_top(added):
        print(f"    + {name:<28} {n:>4}")
    print()
    print("  删除文件按顶层目录：")
    for name, n in by_top(removed):
        print(f"    - {name:<28} {n:>4}")
    print()
    print("  修改文件：")
    for f in modified:
        print(f"    M {f}")
    print()

    print("-" * 78)
    print("三、本地存在但远程没有的顶层目录")
    print("-" * 78)
    local_top = {f.split("/")[0] for f in local_files}
    remote_top = {f.split("/")[0] for f in remote_files}
    for name in sorted(local_top - remote_top):
        n = sum(1 for f in local_files if f.startswith(name + "/"))
        print(f"  {name:<28} {n:>4} 个文件（本地独有）")
    print()
    print("  远程存在但本地已无的顶层目录：")
    for name in sorted(remote_top - local_top):
        n = sum(1 for f in remote_files if f.startswith(name + "/"))
        print(f"  {name:<28} {n:>4} 个文件（已删除）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
