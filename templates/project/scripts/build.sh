#!/bin/bash
# 完整打包：编译 + 出 .deb/.ipa。
# 从 Windows 调用时请不要内联进 wsl -c "..."，PowerShell 会先展开 $ 变量。
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/<项目>/scripts/build.sh"
set -u
cd "$(dirname "$0")/.." || exit 1
export THEOS="${THEOS:-/root/theos}"

# 全新工程里 .theos/ 还不存在，重定向会先于 make 失败，报错信息指向不存在的目录。
mkdir -p .theos

make clean package FINALPACKAGE=1 > .theos/build.log 2>&1
rc=$?
tail -25 .theos/build.log
if [ $rc -ne 0 ]; then
	echo "--- 构建失败，完整日志：$(pwd)/.theos/build.log ---" >&2
	exit $rc
fi

echo "=== 产物 ==="
ls -lh packages/ 2>/dev/null
