#!/bin/bash
# Dedicated offline regression entry point. Never launch/install an app,
# acquire system permissions, invoke a provider, or deliver native events.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
passed=0
run() {
    local name="$1"; shift
    printf '\n== %s ==\n' "$name"
    if "$@"; then
        passed=$((passed + 1))
        printf 'PASS suite %s\n' "$name"
    else
        printf 'FAIL suite %s (%d suites passed)\n' "$name" "$passed" >&2
        exit 1
    fi
}
run local-native-acceptance-build-only bash Scripts/run-local-native-acceptance.sh check
run watchdog bash Scripts/run-workspace-stop-watchdog.sh
for suite in workspace-private-fixture workspace-identity workspace-mutual workspace-handshake workspace-grant workspace-port; do
    run "$suite" bash Scripts/run-actions.sh "$suite"
done
run window-readonly bash Scripts/run-session.sh window-readonly
run home-short bash Scripts/run-session.sh home-short

# Typecheck actual ordinary application against real module boundaries,
# without producing signed apps, verifying installed bundles, or launching.
compile_dir="$(mktemp -d "${TMPDIR:-/tmp}/skyagent-typecheck.XXXXXXXX")"
trap 'rm -rf -- "$compile_dir"' EXIT
mkdir "$compile_dir/cache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$compile_dir/cache" -I "$compile_dir")
typecheck_app() {
    local part name folder
    for part in SkyAgentCore:SkyAgentCore SkyAgentCapture:SkyAgentCapture SkyAgentPerception:SkyAgentPerception SkyAgentModels:SkyAgentModels SkyAgentFlashKit:SkyAgentFlash SkyAgentActions:ActionLab SkyAgentSessionKit:SkyAgentSession; do
        name="${part%%:*}"; folder="${part#*:}"
        xcrun swiftc "${flags[@]}" -module-name "$name" -emit-module -emit-module-path "$compile_dir/$name.swiftmodule" Sources/"$folder"/*.swift || return 1
    done
    xcrun swiftc "${flags[@]}" -module-name SkyAgentApp -typecheck Sources/SkyAgentApp/*.swift
}
run ordinary-app-source-typecheck typecheck_app
printf '\nPASS %d suites; offline tests + ordinary app source typecheck only\n' "$passed"
