#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUILD="$PWD/build/direct/perception"
mkdir -p "$BUILD/ModuleCache"
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -module-cache-path "$BUILD/ModuleCache" -parse-as-library -O \
  Sources/SkyAgentPerception/*.swift Tests/Perception/*.swift -o "$BUILD/Checks"
"$BUILD/Checks"
