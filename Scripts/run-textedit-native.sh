#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mode=check
if [[ $# -gt 0 ]]; then mode="$1"; fi
case "$mode" in check|build) ;; *) exit 2;; esac
out=build/textedit-native-v1
mkdir -p "$out/cache"
set -- -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 -swift-version 5 -parse-as-library -module-cache-path "$out/cache"
xcrun swiftc "$@" Tests/TextEditNative/{Policy,Checks}.swift -o "$out/Checks"
"$out/Checks"
xcrun swiftc "$@" Tests/LocalNativeAcceptance/LocalMouseEvents.swift Tests/TextEditNative/{Policy,App}.swift -o "$out/TextEditAcceptance"
if [[ "$mode" == check ]]; then echo 'PASS TextEdit adapter compiled, not launched';exit 0;fi
app="$out/SkyAgentTextEditAcceptance.app"
[[ ! -e "$app" && ! -L "$app" ]] || { echo 'Preserve exact candidate';exit 3; }
mkdir -p "$app/Contents/MacOS"
cp "$out/TextEditAcceptance" "$app/Contents/MacOS/"
/usr/libexec/PlistBuddy -c 'Add :CFBundleIdentifier string com.skyagent.texteditacceptance' "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :CFBundleName string SkyAgent TextEdit Acceptance' "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :CFBundleExecutable string TextEditAcceptance' "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :CFBundlePackageType string APPL' "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo 'Built sender only. No receiver, installation, app launch, permission or native input.'
