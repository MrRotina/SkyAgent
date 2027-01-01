#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build="$PWD/build/direct/actions"
mkdir -p "$build/ModuleCache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$build/ModuleCache")
case "${1:-build}" in
    test|guard-test)
        entry=Tests/Actions/Checks.swift
        if [[ "$1" == guard-test ]]; then entry=Tests/Actions/GuardChecks.swift; fi
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,Panel,Guarded,NativeBoard}.swift "$entry" -o "$build/Checks"
        exec "$build/Checks" ;;
    workspace-grant)
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,SessionBoard,WorkspaceGrant}.swift Tests/Actions/WorkspaceGrantChecks.swift -o "$build/WorkspaceGrantChecks"
        exec "$build/WorkspaceGrantChecks" ;;
    workspace-port)
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,SessionBoard,WorkspaceGrant}.swift Tests/Actions/{FixtureWorkspacePort,WorkspacePortChecks}.swift -o "$build/WorkspacePortChecks"
        exec "$build/WorkspacePortChecks" ;;
    workspace-handshake)
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,SessionBoard,WorkspaceHandshake}.swift Tests/Actions/WorkspaceHandshakeChecks.swift -o "$build/WorkspaceHandshakeChecks"
        exec "$build/WorkspaceHandshakeChecks" ;;
    workspace-mutual)
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,SessionBoard,WorkspaceHandshake,WorkspaceMutualHandshake}.swift Tests/Actions/WorkspaceMutualHandshakeChecks.swift -o "$build/WorkspaceMutualHandshakeChecks"
        exec "$build/WorkspaceMutualHandshakeChecks" ;;
    calibration)
        xcrun swiftc "${flags[@]}" Sources/ActionLab/{Actions,Guarded,NativeBoard}.swift Tests/Actions/Calibration.swift -o "$build/Calibration"
        exec "$build/Calibration" ;;
    probe-build)
        app="$PWD/build/SkyAgentActionProbe.app"
        mkdir -p "$app/Contents/MacOS"
        xcrun swiftc "${flags[@]}" -O Sources/ActionLab/{Actions,Guarded,NativeBoard}.swift Tests/NativeProbe/Probe.swift -o "$app/Contents/MacOS/SkyAgentActionProbe"
        cp Tests/NativeProbe/Info.plist "$app/Contents/Info.plist"
        codesign --force --sign - "$app"
        codesign --verify --strict "$app"
        echo "Built only. Native probe not launched." ;;
    build)
        app="$PWD/build/SkyAgentActionLab.app"
        mkdir -p "$app/Contents/MacOS"
        xcrun swiftc "${flags[@]}" -O Sources/ActionLab/*.swift Sources/ActionDemo/App.swift -o "$app/Contents/MacOS/SkyAgentActionLab"
        cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SkyAgentActionLab</string>
<key>CFBundleIdentifier</key><string>com.skyagent.actionlab</string>
<key>CFBundleName</key><string>SkyAgentActionLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
        codesign --force --sign - "$app"
        codesign --verify --strict "$app"
        echo "Built build/SkyAgentActionLab.app" ;;
    *) exit 2 ;;
esac
