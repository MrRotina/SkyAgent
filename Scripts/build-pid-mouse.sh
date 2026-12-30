#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Keep the prior AXPress build and its signature intact.
b=build/direct/pid-mouse
app=build/Benchmark/SkyAgentPressController.app
fixture=build/Benchmark/SkyAgent.app/Contents/MacOS/ClickTarget
case "$#:${1-}" in
  0:|1:--verify-only|1:--prepare-host) ;;
  *) echo "Usage: $0 [--verify-only]" >&2; exit 2 ;;
esac

# Static packaging checks cannot establish OS permission.
binary="$app/Contents/MacOS/SkyAgentPressController"
for path in build build/Benchmark "$app" "$app/Contents" "$app/Contents/MacOS" "$binary" \
            build/Benchmark/SkyAgent.app build/Benchmark/SkyAgent.app/Contents \
            build/Benchmark/SkyAgent.app/Contents/MacOS "$fixture"; do
  if [[ -L "$path" ]]; then echo "Refusing redirected benchmark artifacts" >&2; exit 1; fi
done
verify_pair() {
  codesign --verify --strict -R='identifier "com.skyagent.presscontroller"' "$app"
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == com.skyagent.presscontroller ]]
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")" == SkyAgentPressController ]]
  # Consistency check for the Swift literal. Runtime SecCode checks remain mandatory.
  LC_ALL=C grep -aFq "$hash" "$binary" || { echo "Missing current ClickTarget pin" >&2; exit 1; }
  echo "PASS dedicated bundle, executable, strict signatures and fixture pin. Permissions untested."
}
codesign --verify --strict -R='identifier "ClickTarget"' "$fixture"
hash=$(codesign -dv --verbose=4 "$fixture" 2>&1 | sed -n 's/^CDHash=//p')
[[ "$hash" =~ ^[0-9a-f]{40}$ ]]
if [[ "${1:-}" == --verify-only ]]; then
  verify_pair
  exit 0
fi
mkdir -p "$b/ModuleCache" "$app/Contents/MacOS"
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
  Sources/ActionLab/ClickTargetPolicy.swift Tests/PIDMouse/Controller.swift Tests/Benchmark/PIDCheck.swift "$b/FixtureHash.swift" \
  -o "$app/Contents/MacOS/SkyAgentPressController"
codesign --force --sign - "$app"
verify_pair

if [[ "${1:-}" == --prepare-host ]]; then
  controller=$(codesign -dv --verbose=4 "$binary" 2>&1 | sed -n 's/^CDHash=//p')
  [[ "$controller" =~ ^[0-9a-f]{40}$ ]]
  # The containing host is signed after embedding the two expected hashes.
  resources=build/Benchmark/SkyAgent.app/Contents/Resources
  mkdir -p "$resources"
  [[ ! -L "$resources" && ! -L "$resources/ControllerPair.txt" ]]
  printf '%s\n%s\n' "$hash" "$controller" > "$resources/ControllerPair.txt"
fi
