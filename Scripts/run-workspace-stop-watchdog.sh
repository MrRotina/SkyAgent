#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="$(mktemp -d "${TMPDIR:-/tmp}/skyagent-stop-watchdog.XXXXXX")"
trap 'rm -rf -- "$build"' EXIT
xcrun swiftc -target "$(uname -m)-apple-macos13.0" -swift-version 5 -parse-as-library \
  Sources/ActionLab/WorkspaceStopWatchdog.swift Tests/Actions/WorkspaceStopWatchdogChecks.swift \
  -o "$build/WorkspaceStopWatchdogChecks"
"$build/WorkspaceStopWatchdogChecks"
