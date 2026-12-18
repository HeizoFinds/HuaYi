#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-$HOME/Applications}"
app="$destination/HuaYi.app"
if [[ -e "$app" || -L "$app" || -e "$destination/划译.app" ||
  ( $# == 0 && ( -e /Applications/HuaYi.app || -e /Applications/划译.app ) ) ]]; then
  echo "已有划译，未覆盖。更新方法请看 README 的「更新与卸载」。" >&2
  exit 1
fi
bash build.sh
mkdir -p "$destination"
ditto "build/HuaYi.app" "$app"
codesign --verify --strict "$app"
echo "已安装到 ${app}。按 ⌘ 空格，输入 huayi，选择 HuaYi 应用并回车。"
