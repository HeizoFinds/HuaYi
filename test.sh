#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/cache
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos26.4 \
  -module-cache-path "$PWD/build/cache" Sources/{TranslationEngine,Selection,SelectionService,Guide,GuideWindows,SetupObservation,SetupAssistant,PermissionDemo}.swift Tests/Checks.swift -o build/checks
build/checks "$@"
