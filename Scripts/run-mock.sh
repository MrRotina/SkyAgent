#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-demo}" in
    demo) entry=Sources/SkyAgentMock/Offline.swift ;;
    test) entry=Tests/Models/Checks.swift ;;
    *) echo "Usage: $0 [demo|test]" >&2; exit 2 ;;
esac
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build="$PWD/build/direct/mock"
mkdir -p "$build/ModuleCache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$build/ModuleCache")
xcrun swiftc "${flags[@]}" -emit-module -emit-library -static -module-name SkyAgentModels \
    -emit-module-path "$build/SkyAgentModels.swiftmodule" Sources/SkyAgentModels/*.swift \
    -o "$build/libSkyAgentModels.a"
xcrun swiftc "${flags[@]}" -I "$build" -L "$build" -lSkyAgentModels "$entry" -o "$build/${1:-demo}"
exec "$build/${1:-demo}"
