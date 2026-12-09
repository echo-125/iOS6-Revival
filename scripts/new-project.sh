#!/bin/bash
# 从 templates/project 生成一个新的 iOS 6 App 工程。
#   new-project.sh <AppName> <bundle.id> [中文描述]
# 例：
#   bash scripts/new-project.sh MyApp com.you.myapp "我的第一个 iOS 6 App"
#
# 生成的工程落在本工作区的 <AppName>/ 子目录，绝不写回根目录。
set -euo pipefail

WS="$(cd "$(dirname "$0")/.." && pwd)"
TPL="$WS/templates/project"

NAME="${1:-}"
BID="${2:-}"
DESC="${3:-iOS 6 App}"

if [[ -z "$NAME" || -z "$BID" ]]; then
	echo "用法: new-project.sh <AppName> <bundle.id> [描述]" >&2
	exit 1
fi

# 项目名会成为 .app 目录名和可执行文件名，只能是纯 ASCII 字母数字。
if [[ ! "$NAME" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
	echo "AppName 必须是 ^[A-Za-z][A-Za-z0-9]*（当前：'$NAME'）" >&2
	exit 1
fi
if [[ ! "$BID" =~ ^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)+$ ]]; then
	echo "bundle id 必须是反向域名小写，如 com.you.myapp（当前：'$BID'）" >&2
	exit 1
fi

DEST="$WS/$NAME"
if [[ -e "$DEST" ]]; then
	echo "$DEST 已存在，换个名字或先删掉它" >&2
	exit 1
fi

# URL scheme：取项目名小写，去掉非字母数字
SCHEME="$(printf '%s' "$NAME" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9')"

mkdir -p "$DEST"
cp -a "$TPL/." "$DEST/"

# 占位符替换。用 | 作分隔符，避免 bundle id 里的 . 被当正则。
while IFS= read -r -d '' f; do
	sed -i \
		-e "s|__APPNAME__|$NAME|g" \
		-e "s|__BUNDLEID__|$BID|g" \
		-e "s|__URLSCHEME__|$SCHEME|g" \
		-e "s|__DESCRIPTION__|$DESC|g" \
		-e "s|__MAINTAINER__|$(whoami)|g" \
		"$f"
done < <(find "$DEST" -type f -print0)

# 所有脚本与 postinst 必须是 LF 换行（本工作区在 DrvFS，Windows 侧编辑器可能写入 CRLF）。
while IFS= read -r -d '' f; do
	sed -i 's/\r$//' "$f"
done < <(find "$DEST" -type f \( -name '*.sh' -o -name 'postinst' -o -name 'Makefile' \) -print0)

chmod 0755 "$DEST"/scripts/*.sh "$DEST"/layout/DEBIAN/postinst

# 确认没有残留占位符
if grep -rn '__APPNAME__\|__BUNDLEID__\|__URLSCHEME__\|__DESCRIPTION__\|__MAINTAINER__' "$DEST" >/dev/null 2>&1; then
	echo "警告：还有未替换的占位符：" >&2
	grep -rn '__APPNAME__\|__BUNDLEID__\|__URLSCHEME__\|__DESCRIPTION__\|__MAINTAINER__' "$DEST" >&2
	exit 1
fi

cat <<EOF
已创建：$DEST
  App 名     : $NAME
  bundle id  : $BID
  URL scheme : $SCHEME://
  日志路径   : /var/mobile/$NAME.log
  trigger    : /var/mobile/${NAME}_autotest.trigger

下一步：
  1) 编译  wsl -d Ubuntu-26.04-LTS -- bash "$DEST/scripts/build.sh"
  2) 门禁  wsl -d Ubuntu-26.04-LTS -- bash "$DEST/scripts/verify.sh"
  3) 记账  在本工作区 AGENT.md 第 10 节的表格里追加一行
EOF
