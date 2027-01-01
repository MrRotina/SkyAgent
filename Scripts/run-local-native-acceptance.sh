#!/bin/bash
# Check is offline only. Build creates a separate, local ad-hoc test bundle.
# Neither mode launches it, requests permission or emits any input.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
case "${1:-check}" in check|build) ;; *) exit 2 ;; esac
tmp="$(mktemp -d "${TMPDIR:-/tmp}/skyagent-local-native.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/cache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$tmp/cache")
xcrun swiftc "${flags[@]}" Tests/LocalNativeAcceptance/{LocalInputGate,GateChecks}.swift -o "$tmp/GateChecks"
"$tmp/GateChecks" || exit 1
xcrun swiftc "${flags[@]}" Tests/LocalNativeAcceptance/{LocalMouseEvents,EventChecks}.swift -o "$tmp/EventChecks"
"$tmp/EventChecks" || exit 1
xcrun swiftc "${flags[@]}" -D LOCAL_NATIVE_ACCEPTANCE Tests/LocalNativeAcceptance/{LocalInputGate,LocalMouseEvents,LocalNativeAcceptance}.swift -o "$tmp/LocalNativeAcceptance"
if [[ "${1:-check}" == check ]]; then
    echo "PASS local native test executable compiled, not launched. No system event or permission change."
    exit 0
fi
app="$PWD/build/LocalNativeAcceptance/SkyAgentLocalNativeAcceptance.app"
[[ ! -e "$app" && ! -L "$app" && ! -L build && ! -L build/LocalNativeAcceptance ]] || {
    echo "Keep the existing exact candidate; never silently replace or re-sign it." >&2; exit 3
}
mkdir -p "$app/Contents/MacOS"
cp "$tmp/LocalNativeAcceptance" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LocalNativeAcceptance</string>
<key>CFBundleIdentifier</key><string>com.skyagent.localnativeacceptance</string>
<key>CFBundleName</key><string>SkyAgent Local Native Acceptance</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built new local test-only candidate; not installed or launched."
