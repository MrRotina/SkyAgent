#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SWIFT="$(xcrun --find swiftc)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
BUILD="$PWD/build/direct/test"
mkdir -p "$BUILD/ModuleCache"
FLAGS=(-sdk "$SDK" -target arm64-apple-macos13.0 -swift-version 5 -module-cache-path "$BUILD/ModuleCache")
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCore \
  -emit-module-path "$BUILD/SkyAgentCore.swiftmodule" Sources/SkyAgentCore/*.swift -o "$BUILD/libSkyAgentCore.a"
cat > "$BUILD/main.swift" <<'RUNNER'
import Foundation
let tests: [(String, () throws -> Void)] = [
    ("configuration", CaptureChecks.configuration),
    ("latest wins", CaptureChecks.latestWins),
    ("reset", CaptureChecks.reset),
    ("initial metrics", CaptureChecks.metrics),
    ("concurrent publication", CaptureChecks.concurrentPublish),
    ("slow consumer", CaptureChecks.slowConsumer),
    ("session mailboxes", CaptureChecks.sessionMailboxes),
    ("rolling latency", CaptureChecks.rollingLatency),
    ("invalid latency", CaptureChecks.invalidLatency)
]
var failures = 0
for (name, test) in tests {
    do { try test(); print("PASS \(name)") }
    catch { failures += 1; print("FAIL \(name): \(error)") }
}
print("\(tests.count - failures)/\(tests.count) checks passed")
exit(failures == 0 ? 0 : 1)
RUNNER
"$SWIFT" "${FLAGS[@]}" -I "$BUILD" -L "$BUILD" Tests/SkyAgentCoreTests/CaptureChecks.swift \
  "$BUILD/main.swift" -lSkyAgentCore -o "$BUILD/SkyAgentCoreTests"
"$BUILD/SkyAgentCoreTests"
