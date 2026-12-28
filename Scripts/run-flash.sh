#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
entry=Sources/FlashCommand/CLI.swift
if [[ "${1:-}" == test ]]; then entry=Tests/Models/FlashChecks.swift; fi
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build="$PWD/build/direct/flash"
mkdir -p "$build/ModuleCache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$build/ModuleCache")
xcrun swiftc "${flags[@]}" -emit-module -emit-library -static -module-name SkyAgentModels \
    -emit-module-path "$build/SkyAgentModels.swiftmodule" Sources/SkyAgentModels/*.swift \
    -o "$build/libSkyAgentModels.a"
if [[ "${1:-}" == desktop-test ]]; then entry=Tests/Models/DesktopChecks.swift; fi
if [[ "$entry" == Tests/* ]]; then
    xcrun swiftc "${flags[@]}" -I "$build" -L "$build" -lSkyAgentModels Sources/SkyAgentFlash/*.swift "$entry" -o "$build/$(basename "$entry" .swift)"
else
    xcrun swiftc "${flags[@]}" -I "$build" -emit-module -emit-library -static -module-name SkyAgentFlashKit \
        -emit-module-path "$build/SkyAgentFlashKit.swiftmodule" Sources/SkyAgentFlash/*.swift -o "$build/libSkyAgentFlashKit.a"
    xcrun swiftc "${flags[@]}" -I "$build" -L "$build" -lSkyAgentFlashKit -lSkyAgentModels "$entry" -o "$build/CLI"
fi
exec "$build/$(basename "$entry" .swift)" "$@"
