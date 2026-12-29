#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Keep the prior AXPress build and its signature intact.
b=build/direct/pid-mouse
app=build/Benchmark/SkyAgentPressController.app
fixture=build/Benchmark/SkyAgent.app/Contents/MacOS/ClickTarget
mkdir -p "$b/ModuleCache" "$app/Contents/MacOS"
codesign --verify --strict "$fixture"
hash=$(codesign -dv --verbose=4 "$fixture" 2>&1 | sed -n 's/^CDHash=//p')
[[ "$hash" =~ ^[0-9a-f]{40}$ ]]
printf 'let fixtureHash = "%s"\n' "$hash" > "$b/FixtureHash.swift"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.skyagent.presscontroller</string>
<key>CFBundleExecutable</key><string>SkyAgentPressController</string>
<key>CFBundleName</key><string>SkyAgentPressController</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" \
  Tests/PIDMouse/Controller.swift Tests/Benchmark/PIDCheck.swift "$b/FixtureHash.swift" \
  -o "$app/Contents/MacOS/SkyAgentPressController"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
