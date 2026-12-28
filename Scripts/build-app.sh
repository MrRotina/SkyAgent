#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-debug}"
case "$CONFIG" in debug|release) ;; *) echo "Usage: $0 [debug|release]" >&2; exit 2;; esac

# Use the installed Xcode toolchain, without changing global developer settings.
# Direct swiftc builds avoid SwiftPM's nested manifest sandbox in managed workspaces.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SWIFT="$(xcrun --find swiftc)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
BUILD="$PWD/build/direct/$CONFIG"
mkdir -p "$BUILD/ModuleCache"
FLAGS=(-sdk "$SDK" -target arm64-apple-macos13.0 -swift-version 5 -module-cache-path "$BUILD/ModuleCache")
if [[ "$CONFIG" == release ]]; then FLAGS+=(-O); else FLAGS+=(-Onone -g -enable-testing); fi
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCore \
  -emit-module-path "$BUILD/SkyAgentCore.swiftmodule" Sources/SkyAgentCore/*.swift -o "$BUILD/libSkyAgentCore.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCapture \
  -I "$BUILD" -emit-module-path "$BUILD/SkyAgentCapture.swiftmodule" Sources/SkyAgentCapture/*.swift -o "$BUILD/libSkyAgentCapture.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -module-name SkyAgentApp -I "$BUILD" -L "$BUILD" \
  Sources/SkyAgentApp/*.swift -lSkyAgentCapture -lSkyAgentCore -o "$BUILD/SkyAgent"
APP="$PWD/build/SkyAgent.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/SkyAgent" "$APP/Contents/MacOS/SkyAgent"
cp "$PWD/Scripts/Info.plist" "$APP/Contents/Info.plist"
# Local ad hoc signature, not a distribution certificate.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP"
