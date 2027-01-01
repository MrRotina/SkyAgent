#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
b=build/direct/isolated
mkdir -p "$b/ModuleCache"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" \
  Tests/PressFixture/Main.swift -o "$b/PressFixture"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" \
  Tests/IsolatedPress/*.swift -o "$b/Checks"
exec "$b/Checks"
