#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-$HOME/Applications}"
app="$destination/划译.app"
if [[ -e "$app" || -L "$app" || ( $# == 0 && -e /Applications/划译.app ) ]]; then
  echo "已有划译，未覆盖。更新方法请看 README 的「更新与卸载」。" >&2
  exit 1
fi
bash build.sh
mkdir -p "$destination"
ditto "build/划译.app" "$app"
codesign --verify --strict "$app"
echo "已安装到 ${app}。请双击划译，或在聚焦搜索中输入「划译」。"
