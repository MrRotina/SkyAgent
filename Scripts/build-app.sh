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
if [[ "${SYNTHETIC_TEST:-0}" == 1 && "${CLEANUP_FAULT:-0}" == 1 ]]; then FLAGS+=(-D CLEANUP_FAULT); fi
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCore \
  -emit-module-path "$BUILD/SkyAgentCore.swiftmodule" Sources/SkyAgentCore/*.swift -o "$BUILD/libSkyAgentCore.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCapture \
  -I "$BUILD" -emit-module-path "$BUILD/SkyAgentCapture.swiftmodule" Sources/SkyAgentCapture/*.swift -o "$BUILD/libSkyAgentCapture.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentPerception \
  -emit-module-path "$BUILD/SkyAgentPerception.swiftmodule" Sources/SkyAgentPerception/*.swift -o "$BUILD/libSkyAgentPerception.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentModels \
  -emit-module-path "$BUILD/SkyAgentModels.swiftmodule" Sources/SkyAgentModels/*.swift -o "$BUILD/libSkyAgentModels.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentFlashKit \
  -I "$BUILD" -emit-module-path "$BUILD/SkyAgentFlashKit.swiftmodule" Sources/SkyAgentFlash/*.swift -o "$BUILD/libSkyAgentFlashKit.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentActions \
  -emit-module-path "$BUILD/SkyAgentActions.swiftmodule" Sources/ActionLab/*.swift -o "$BUILD/libSkyAgentActions.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -I "$BUILD" -module-name SkyAgentSessionKit \
  -emit-module-path "$BUILD/SkyAgentSessionKit.swiftmodule" Sources/SkyAgentSession/*.swift -o "$BUILD/libSkyAgentSessionKit.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/Pattern.swift -o "$BUILD/SyntheticPattern"
APP="$PWD/build/SkyAgent.app"
if [[ "${SYNTHETIC_TEST:-0}" == 1 ]]; then
  APP="$PWD/build/Benchmark/SkyAgent.app"
  "$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/Markers.swift -o "$BUILD/Markers"
  "$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/ClickTarget.swift Sources/ActionLab/ClickTargetPolicy.swift -o "$BUILD/ClickTarget"
  FLAGS+=(-D SYNTHETIC_TEST Tests/Benchmark/Run.swift Tests/Benchmark/Alignment.swift Tests/Benchmark/VisualClick.swift)
fi
"$SWIFT" "${FLAGS[@]}" -parse-as-library -module-name SkyAgentApp -I "$BUILD" -L "$BUILD" \
  Sources/SkyAgentApp/*.swift -lSkyAgentSessionKit -lSkyAgentActions -lSkyAgentFlashKit -lSkyAgentModels -lSkyAgentCapture -lSkyAgentPerception -lSkyAgentCore -o "$BUILD/SkyAgent"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/SkyAgent" "$APP/Contents/MacOS/SkyAgent"
cp "$PWD/Scripts/Info.plist" "$APP/Contents/Info.plist"
# Local ad hoc signature, not a distribution certificate.
if [[ "${SYNTHETIC_TEST:-0}" == 1 ]]; then cp "$BUILD/Markers" "$BUILD/ClickTarget" "$APP/Contents/MacOS/"; fi
cp "$BUILD/SyntheticPattern" "$APP/Contents/MacOS/"
if [[ "${PAIRED_HOME:-0}" == 1 ]]; then
  [[ "${SYNTHETIC_TEST:-0}" == 1 ]] || { echo "Paired Home requires the benchmark host"; exit 2; }
  codesign --force --sign - --identifier ClickTarget "$APP/Contents/MacOS/ClickTarget"
  bash Scripts/build-pid-mouse.sh --prepare-host
elif [[ "${SYNTHETIC_TEST:-0}" == 1 && -e "$APP/Contents/Resources/ControllerPair.txt" ]]; then
  echo "Stale paired host. Use an isolated build directory."; exit 2
fi
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP"
