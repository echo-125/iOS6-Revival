#!/bin/bash
# 完整打包：编译 + 出 .deb/.ipa。
# 从 Windows 调用时不要内联进 wsl -c "..."：PowerShell 会先展开 $ 变量。
#   wsl -d Ubuntu-26.04-LTS -- bash "/mnt/d/workspace/agent/ios6/MorningHubIOS6/scripts/build.sh"
#
# 自测包：先 export MH_AUTOTEST=1（同样需要 WSLENV 透传），会让二进制里带上自测跑者。
set -u
cd "$(dirname "$0")/.." || exit 1
export THEOS="${THEOS:-/root/theos}"

# 全新工程里 .theos/ 还不存在，重定向会先于 make 失败，报错信息指向不存在的目录。
mkdir -p .theos

EXTRA=""
if [ "${MH_AUTOTEST:-0}" = "1" ]; then
	EXTRA="MH_AUTOTEST=1"
	echo "=== 构建模式：自测包（MH_AUTOTEST=1）==="
fi

# shellcheck disable=SC2086
make clean package FINALPACKAGE=1 $EXTRA > .theos/build.log 2>&1
rc=$?
tail -25 .theos/build.log
if [ $rc -ne 0 ]; then
	echo "--- 构建失败，完整日志：$(pwd)/.theos/build.log ---" >&2
	exit $rc
fi

echo "=== 产物 ==="
ls -lh packages/ 2>/dev/null
echo
echo "=== 二进制体积（deb 内解出的可执行文件）==="
DEB=$(ls -t packages/*.deb 2>/dev/null | head -1)
if [ -n "$DEB" ]; then
	T=$(mktemp -d .theos/size.XXXXXX)
	dpkg-deb -x "$DEB" "$T"
	APP=$(find "$T/var/mobile/LegacyApps" -maxdepth 1 -name '*.app' | head -1)
	if [ -n "$APP" ]; then
		ls -l "$APP/$(basename "$APP" .app)"
		du -sh "$APP"
	fi
	rm -rf "$T"
fi
