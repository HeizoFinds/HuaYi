#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -m)" != "arm64" ]]; then
  echo "请在 Apple 芯片 Mac 上使用原生终端构建。" >&2
  exit 1
fi
out="$PWD/build"
app="$out/HuaYi.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out/cache" "$out/AppIcon.iconset"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp NOTICE "$app/Contents/Resources/NOTICE.txt"
xcrun swiftc -module-cache-path "$out/cache" Tools/Icon.swift -o "$out/make-icon"
"$out/make-icon" "$out/AppIcon.iconset"
iconutil -c icns "$out/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos26.4 \
  -module-cache-path "$out/cache" -O Sources/*.swift -o "$app/Contents/MacOS/HuaYi"
codesign --force --sign - --options runtime --timestamp=none "$app"
codesign --verify --strict "$app"
echo "构建完成，文件位于 build/HuaYi.app。"
