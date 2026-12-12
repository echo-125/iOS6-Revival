#!/bin/bash
# 一次性修掉「selector: 后面直接写方法名」这类编译错误。
# 正确写法必须带 @selector(...)。这个脚本把 `selector:name:` 变成 `selector:@selector(name:)`。
set -eu
cd "$(dirname "$0")/.."

python3 - <<'PY'
import re, glob, io

# 匹配 selector: 后面跟着一个裸标识符（方法名），再接字母
pattern = re.compile(r'selector:\s*([A-Za-z_][A-Za-z0-9_]*)(:)')

changed = []
# 源码已按职责分到 src/ 子目录，必须递归找；写死 '*.m' 会静默匹配不到任何文件。
for path in sorted(glob.glob('src/**/*.m', recursive=True) + glob.glob('cli/*.m')):
    with io.open(path, encoding='utf-8') as fh:
        src = fh.read()
    def repl(m):
        name = m.group(1) + m.group(2)
        return 'selector:@selector(%s)' % name
    new, n = pattern.subn(repl, src)
    if n:
        with io.open(path, 'w', encoding='utf-8') as fh:
            fh.write(new)
        changed.append((path, n))

for p, n in changed:
    print('fixed %-40s %d 处' % (p, n))
if not changed:
    print('没有需要修的地方')
PY
