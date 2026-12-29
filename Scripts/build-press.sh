#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
b=build/direct/isolated
app=build/SkyAgentPressController.app
extra=()
case "${1:---stop-only}" in
  --stop-only) extra=(-D STOP_ONLY) ;;
  --controller) extra=(-D PRESS_CONTROLLER) ;;
  *) exit 2 ;;
esac
child="$app/Contents/PlugIns/PressFixture.app"
mkdir -p "$b/ModuleCache" "$child/Contents/MacOS" "$app/Contents/MacOS"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 -swift-version 5 -parse-as-library -O -module-cache-path "$b/ModuleCache")
bundle() {
cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$2</string>
<key>CFBundleIdentifier</key><string>com.skyagent.$3</string>
<key>CFBundleName</key><string>$2</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$1"
codesign --verify --strict "$1"
}
xcrun swiftc "${flags[@]}" Tests/PressFixture/Main.swift -o "$child/Contents/MacOS/PressFixture"
bundle "$child" PressFixture pressfixture
hash=$(codesign -dv --verbose=4 "$child" 2>&1 | sed -n 's/^CDHash=//p')
[[ "$hash" =~ ^[0-9a-f]{40}$ ]]
printf 'let fixtureHash = "%s"\n' "$hash" > "$b/FixtureHash.swift"
sources=(Tests/IsolatedPress/{Trial,Stop,Handshake}.swift)
if [[ "${1:---stop-only}" == --controller ]]; then sources+=(Tests/IsolatedPress/FixturePort.swift); fi
xcrun swiftc "${flags[@]}" "${extra[@]}" "${sources[@]}" Tests/PressController/*.swift "$b/FixtureHash.swift" -o "$app/Contents/MacOS/SkyAgentPressController"
bundle "$app" SkyAgentPressController presscontroller
codesign --verify --deep --strict "$app"
echo "Signed controller and fixture. No launch or permission request."
