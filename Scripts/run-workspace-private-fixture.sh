#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tmp="$(mktemp -d /tmp/skyagent-fixture.XXXXXXXX)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/cache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$tmp/cache" -D WORKSPACE_CODE_FIXTURE)
xcrun swiftc "${flags[@]}" -D FIXTURE_ENDPOINT Sources/ActionLab/{WorkspaceCodeIdentity,WorkspaceStopWatchdog}.swift Tests/Actions/WorkspacePrivateFixture.swift -o "$tmp/FixtureEndpoint"
xcrun swiftc "${flags[@]}" Sources/ActionLab/{WorkspaceCodeIdentity,WorkspaceStopWatchdog}.swift Tests/Actions/WorkspacePrivateFixture.swift -o "$tmp/FixtureHost"
read_pin() {
    local signing
    signing="$(codesign -d -r- --verbose=4 "$1" 2>&1)"
    name="$(printf '%s\n' "$signing" | sed -n 's/^Identifier=//p')"
    hash="$(printf '%s\n' "$signing" | sed -n 's/^CDHash=//p')"
    designated="$(printf '%s\n' "$signing" | sed -n 's/^# designated => //p')"
    [[ -n "$name" && "$hash" =~ ^[0-9a-f]{40}$ && -n "$designated" ]]
    [[ "$(printf '%s\n' "$signing" | sed -n 's/^Signature=//p')" == adhoc ]]
}
read_pin "$tmp/FixtureEndpoint"
endpoint_name="$name"; endpoint_hash="$hash"; endpoint_designated="$designated"
read_pin "$tmp/FixtureHost"
host_name="$name"; host_hash="$hash"; host_designated="$designated"
[[ "$host_name" != "$endpoint_name" && "$host_hash" != "$endpoint_hash" ]]
run_case() {
    local case_name="$1" endpoint_mode="$2" host_mode="$3"
    local socket="$tmp/$case_name.sock" peer_name="$host_name" expected_endpoint="$endpoint_name"
    [[ "$case_name" != wrong-host ]] || peer_name="$host_name.wrong"
    [[ "$case_name" != wrong-endpoint ]] || expected_endpoint="$endpoint_name.wrong"
    "$tmp/FixtureEndpoint" "$socket" "$peer_name" "$host_hash" "$host_designated" "$endpoint_mode" > "$tmp/$case_name.endpoint" 2>&1 &
    local child=$!
    local i host_status=0 endpoint_status=0
    for i in {1..100}; do [[ ! -S "$socket" ]] || break; sleep 0.02; done
    if [[ ! -S "$socket" ]]; then
        wait "$child" || true
        cat "$tmp/$case_name.endpoint"
        return 1
    fi
    "$tmp/FixtureHost" "$socket" "$expected_endpoint" "$endpoint_hash" "$endpoint_designated" "$host_mode" > "$tmp/$case_name.host" 2>&1 || host_status=$?
    wait "$child" || endpoint_status=$?
    if [[ "$case_name" == normal ]]; then
        cat "$tmp/$case_name.host" "$tmp/$case_name.endpoint"
        [[ "$host_status" == 0 && "$endpoint_status" == 0 ]] || return 1
        grep -qx "WATCHDOG released completed count=1" "$tmp/$case_name.endpoint" || return 1
    elif [[ "$case_name" == stop || "$case_name" == disconnect ]]; then
        cat "$tmp/$case_name.host" "$tmp/$case_name.endpoint"
        local reason="$case_name" expected_status=0
        if [[ "$reason" == disconnect ]]; then reason=disconnected; expected_status=2; fi
        [[ "$host_status" == 0 && "$endpoint_status" == "$expected_status" ]] || return 1
        grep -qx "WATCHDOG released $reason count=1" "$tmp/$case_name.endpoint" || return 1
    elif [[ "$case_name" == timeout ]]; then
        cat "$tmp/$case_name.host" "$tmp/$case_name.endpoint"
        [[ "$host_status" == 0 && "$endpoint_status" == 2 ]] || return 1
        grep -qx "WATCHDOG released timeout count=1" "$tmp/$case_name.endpoint" || return 1
    else
        # Reject must happen in the actual separate processes, not just in a
        # harness prediction. No live peer fallback or retry.
        [[ "$host_status" == 2 && "$endpoint_status" == 2 ]] || return 1
        if [[ "$case_name" == wrong-host || "$case_name" == wrong-endpoint ]]; then
            ! grep -q "^WATCHDOG " "$tmp/$case_name.endpoint" || return 1
        else
            [[ "$(grep -c '^WATCHDOG released .* count=1$' "$tmp/$case_name.endpoint")" == 1 ]] || return 1
        fi
        echo "PASS rejected $case_name"
    fi
}
run_case normal normal normal || exit 1
run_case wrong-host normal normal || exit 1
run_case wrong-endpoint normal normal || exit 1
run_case replay normal replay || exit 1
run_case forbidden normal forbidden || exit 1
run_case tamper tamper normal || exit 1
run_case stop normal stop || exit 1
run_case disconnect normal disconnect || exit 1
run_case timeout normal timeout || exit 1
echo "PASS separate private processes; test-only audit-token transport, no system inputs or production identity"
