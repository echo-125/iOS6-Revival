#!/bin/bash
# 门禁：把工程里所有文本文件统一成 LF，并给脚本置可执行位。
# DrvFS 上的 CRLF 会让设备上的 /bin/sh 报 ": not found"。
set -u
cd "$(dirname "$0")/.." || exit 1

find . -type f \( -name '*.sh' -o -name 'postinst' -o -name 'prerm' \
	-o -name 'Makefile' -o -name 'control' -o -name '*.mk' \) \
	-not -path './.theos/*' -not -path './packages/*' -print0 \
	| xargs -0 -r sed -i 's/\r$//'

chmod 0755 scripts/*.sh 2>/dev/null || true
chmod 0755 layout/DEBIAN/postinst layout/DEBIAN/prerm 2>/dev/null || true

echo "=== CRLF 检查（全部应为 0）==="
bad=0
for f in scripts/*.sh layout/DEBIAN/postinst layout/DEBIAN/prerm Makefile control; do
	[ -f "$f" ] || continue
	n=$(grep -c $'\r' "$f" 2>/dev/null || true)
	n=${n:-0}
	printf '  %-34s %s\n' "$f" "$n"
	[ "$n" = "0" ] || bad=1
done
if [ "$bad" != "0" ]; then
	echo "有文件是 CRLF，设备上会报 ': not found'" >&2
	exit 1
fi
echo "全部 LF。"
