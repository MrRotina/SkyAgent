#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-debug}"
case "$CONFIG" in debug|release) ;; *) echo "Usage: $0 [debug|release] [--check-pair|--check-build|--stage|--stage-check]" >&2; exit 2;; esac
check_build=0
stage=0
case "${2:-}" in
  --check-build) check_build=1 ;;
  --stage) stage=1 ;;
  --stage-check) stage=1; check_build=1 ;;
esac
if [[ $# -gt 1 && "$check_build" == 0 && "$stage" == 0 ]]; then
  [[ $# == 2 && "$2" == --check-pair ]] || exit 2
  PAIRED_HOME=1
  SYNTHETIC_TEST=1
fi
if [[ "${SYNTHETIC_TEST:-0}" == 1 && "${PAIRED_HOME:-0}" != 1 &&
      -e build/Benchmark/SkyAgent.app/Contents/Resources/ControllerPair.txt ]]; then
  echo "Stale paired host. Use an isolated build directory." >&2
  exit 2
fi

if [[ "$stage" == 1 || "$check_build" == 1 ]]; then
  [[ $# == 2 && "${SYNTHETIC_TEST:-0}" == 0 && "${PAIRED_HOME:-0}" == 0 ]] || exit 2
  [[ "$stage" == 0 || "$CONFIG" == release ]] || exit 2
fi

# Use the installed Xcode toolchain, without changing global developer settings.
# Direct swiftc builds avoid SwiftPM's nested manifest sandbox in managed workspaces.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SWIFT="$(xcrun --find swiftc)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
BUILD="$PWD/build/direct/$CONFIG"
APP="$PWD/build/SkyAgent.app"
if [[ "$stage" == 1 ]]; then
  BUILD="$PWD/build/direct/release-candidate"
  APP="$PWD/build/ReleaseCandidate/SkyAgent.app"
fi
stamp_release="$APP/Contents/Resources/ReleaseInputs.txt"
release_inputs=""
if [[ "${SYNTHETIC_TEST:-0}" == 0 && "${PAIRED_HOME:-0}" == 0 ]]; then
  # Input hashes include untracked source files. Only the digest enters the bundle.
  release_inputs=$(
    {
      printf '%s\n' "$CONFIG" "$SDK" "$SWIFT"
      "$SWIFT" --version
      xcrun --sdk macosx --show-sdk-build-version
      LC_ALL=C find Sources Scripts Tests/Benchmark -type f -print | LC_ALL=C sort |
        while IFS= read -r path; do shasum -a 256 "$path"; done
    } | shasum -a 256 | awk '{print $1}'
  )
  [[ "$release_inputs" =~ ^[0-9a-f]{64}$ ]]
  if [[ -f "$stamp_release" ]] && printf '%s\n' "$release_inputs" | cmp -s - "$stamp_release"; then
    codesign --verify --strict "$APP"
    echo "Verified unchanged signed build."
    exit 0
  fi
  if [[ "$check_build" == 1 ]]; then
    echo "No matching signed build. Rebuild required."
    exit 3
  fi
fi
if [[ "${2:-}" != --check-pair ]]; then mkdir -p "$BUILD/ModuleCache"; fi
FLAGS=(-sdk "$SDK" -target arm64-apple-macos13.0 -swift-version 5 -module-cache-path "$BUILD/ModuleCache")
if [[ "$CONFIG" == release ]]; then FLAGS+=(-O); else FLAGS+=(-Onone -g -enable-testing); fi
if [[ "${SYNTHETIC_TEST:-0}" == 1 && "${CLEANUP_FAULT:-0}" == 1 ]]; then FLAGS+=(-D CLEANUP_FAULT); fi
# Only reuse an already sealed pair in this checkout. Never trust a cached
# permission result. Recheck both identities before changing the host.
reuse_pair=0
if [[ "${PAIRED_HOME:-0}" == 1 ]]; then
  [[ "${SYNTHETIC_TEST:-0}" == 1 ]] || { echo "Paired Home requires benchmark mode"; exit 2; }
  paired=build/Benchmark/SkyAgent.app
  stamp="$paired/Contents/Resources/ControllerInputs.txt"
  [[ ! -L build/Benchmark && ! -L "$paired" && ! -L "$paired/Contents" &&
     ! -L "$paired/Contents/Resources" && ! -L "$paired/Contents/MacOS" && ! -L "$stamp" ]]
  inputs=$(
    {
      printf '%s\n' "$CONFIG" "$SDK" "$SWIFT" "$PWD" "${CLEANUP_FAULT:-0}"
      "$SWIFT" --version || exit 1
      xcrun --sdk macosx --show-sdk-build-version || exit 1
      shasum -a 256 Scripts/{build-app,build-pid-mouse}.sh Sources/ActionLab/ClickTargetPolicy.swift \
        Tests/Benchmark/{ClickTarget,PIDCheck}.swift Tests/PIDMouse/Controller.swift
    } | shasum -a 256 | awk '{print $1}'
  )
  [[ "$inputs" =~ ^[0-9a-f]{64}$ ]]
  if [[ -f "$stamp" ]] && printf '%s\n' "$inputs" | cmp -s - "$stamp"; then
    bash Scripts/build-pid-mouse.sh --verify-host
    reuse_pair=1
    echo "Verified ClickTarget and controller eligible for reuse."
  fi
  if [[ "${2:-}" == --check-pair ]]; then
    if [[ "$reuse_pair" == 1 ]]; then exit 0; fi
    echo "Pair inputs missing or changed. A paired rebuild is required."
    exit 3
  fi
fi
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCore \
  -emit-module-path "$BUILD/SkyAgentCore.swiftmodule" Sources/SkyAgentCore/*.swift -o "$BUILD/libSkyAgentCore.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentCapture \
  -I "$BUILD" -emit-module-path "$BUILD/SkyAgentCapture.swiftmodule" Sources/SkyAgentCapture/*.swift -o "$BUILD/libSkyAgentCapture.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentPerception \
  -emit-module-path "$BUILD/SkyAgentPerception.swiftmodule" Sources/SkyAgentPerception/*.swift -o "$BUILD/libSkyAgentPerception.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentModels \
  -emit-module-path "$BUILD/SkyAgentModels.swiftmodule" Sources/SkyAgentModels/*.swift -o "$BUILD/libSkyAgentModels.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentFlashKit \
  -I "$BUILD" -emit-module-path "$BUILD/SkyAgentFlashKit.swiftmodule" Sources/SkyAgentFlash/*.swift -o "$BUILD/libSkyAgentFlashKit.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -module-name SkyAgentActions \
  -emit-module-path "$BUILD/SkyAgentActions.swiftmodule" Sources/ActionLab/*.swift -o "$BUILD/libSkyAgentActions.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library -emit-module -emit-library -static -I "$BUILD" -module-name SkyAgentSessionKit \
  -emit-module-path "$BUILD/SkyAgentSessionKit.swiftmodule" Sources/SkyAgentSession/*.swift -o "$BUILD/libSkyAgentSessionKit.a"
"$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/Pattern.swift Tests/Benchmark/WorkspacePattern.swift -o "$BUILD/SyntheticPattern"
if [[ "${SYNTHETIC_TEST:-0}" == 1 ]]; then
  APP="$PWD/build/Benchmark/SkyAgent.app"
  "$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/Markers.swift -o "$BUILD/Markers"
  if [[ "$reuse_pair" == 0 ]]; then
    "$SWIFT" "${FLAGS[@]}" -parse-as-library Tests/Benchmark/ClickTarget.swift Sources/ActionLab/ClickTargetPolicy.swift -o "$BUILD/ClickTarget"
  fi
  FLAGS+=(-D SYNTHETIC_TEST Tests/Benchmark/Run.swift Tests/Benchmark/Alignment.swift Tests/Benchmark/VisualClick.swift)
fi
"$SWIFT" "${FLAGS[@]}" -parse-as-library -module-name SkyAgentApp -I "$BUILD" -L "$BUILD" \
  Sources/SkyAgentApp/*.swift -lSkyAgentSessionKit -lSkyAgentActions -lSkyAgentFlashKit -lSkyAgentModels -lSkyAgentCapture -lSkyAgentPerception -lSkyAgentCore -o "$BUILD/SkyAgent"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/SkyAgent" "$APP/Contents/MacOS/SkyAgent"
cp "$PWD/Scripts/Info.plist" "$APP/Contents/Info.plist"
# Local ad hoc signature, not a distribution certificate.
if [[ "${SYNTHETIC_TEST:-0}" == 1 ]]; then
  cp "$BUILD/Markers" "$APP/Contents/MacOS/"
  if [[ "$reuse_pair" == 0 ]]; then cp "$BUILD/ClickTarget" "$APP/Contents/MacOS/"; fi
fi
cp "$BUILD/SyntheticPattern" "$APP/Contents/MacOS/"
if [[ "${PAIRED_HOME:-0}" == 1 ]]; then
  [[ "${SYNTHETIC_TEST:-0}" == 1 ]] || { echo "Paired Home requires the benchmark host"; exit 2; }
  if [[ "$reuse_pair" == 0 ]]; then
    codesign --force --sign - --identifier ClickTarget "$APP/Contents/MacOS/ClickTarget"
    bash Scripts/build-pid-mouse.sh --prepare-host
    printf '%s\n' "$inputs" > "$stamp"
  fi

fi
if [[ -n "$release_inputs" ]]; then printf '%s\n' "$release_inputs" > "$stamp_release"; fi
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
if [[ "${PAIRED_HOME:-0}" == 1 ]]; then bash Scripts/build-pid-mouse.sh --verify-host; fi
echo "Built: $APP"
