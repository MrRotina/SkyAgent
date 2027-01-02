#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
b=build/direct/session
mkdir -p "$b/ModuleCache"
extra=()
runner=()
case "${1:-demo}" in
demo|interactive) entry=Sources/SessionCLI/Entry.swift ;;
test) entry=Tests/Session/Checks.swift ;;
visual-test) entry=Tests/Session/VisualChecks.swift ;;
live-marker) entry=Tests/Session/LiveMarker.swift ;;
home-short) entry=Tests/Session/HomeShort.swift ;;
home-drafts) entry=Tests/Session/HomeDrafts.swift ;;
planner-drain) entry=Tests/Session/PlannerDrain.swift ;;

ollama-receiver)
    entry=Tests/Session/OllamaReceiver.swift
    extra=(-D OLLAMA_RECEIVER_TEST Sources/SkyAgentPerception/*.swift Tests/Benchmark/WorkspacePattern.swift)
    runner=(python3 Tests/Session/ollama_receiver.py)
    ;;
window-readonly) entry=Tests/Session/ReadOnlyChecks.swift; extra=(Sources/SkyAgentPerception/*.swift Tests/Benchmark/WorkspacePattern.swift) ;;
instruction-vision) entry=Tests/Session/InstructionVision.swift; extra=(Sources/SkyAgentPerception/*.swift Tests/Benchmark/WorkspacePattern.swift) ;;
flash-steps) entry=Tests/Session/FlashSteps.swift ;;
step-feedback) entry=Tests/Session/StepFeedback.swift ;;
instruction) entry=Tests/Session/InstructionChecks.swift ;;
window-query) entry=Tests/Session/WindowQueryChecks.swift; extra=(Sources/SkyAgentPerception/*.swift) ;;
conditions) entry=Tests/Session/Conditions.swift; extra=(Sources/SkyAgentPerception/*.swift Tests/Benchmark/WorkspacePattern.swift Sources/ActionLab/{Guarded,ClickTargetProof}.swift) ;;
window-epoch) entry=Tests/Session/WindowEpoch.swift ;;
rotation) entry=Tests/Session/Rotation.swift; extra=(Sources/SkyAgentPerception/*.swift Tests/Benchmark/WorkspacePattern.swift) ;;
workspace) entry=Tests/Session/WorkspaceChecks.swift; extra=(Sources/SkyAgentPerception/*.swift) ;;
home-follow) entry=Tests/Session/HomeFollow.swift ;;
replan-test) entry=Tests/Session/Replan.swift ;;
short-test) entry=Tests/Session/ShortGoals.swift ;;
loopback) entry=Tests/Session/Loopback.swift ;;
peer) entry=Tests/Session/Peer.swift; extra=(Tests/Session/Wire.swift) ;;
flow) entry=Tests/Session/Flow.swift; extra=(Tests/Session/Wire.swift) ;;
observation) entry=Tests/Session/Observation.swift; extra=(Sources/SkyAgentPerception/*.swift) ;;
*) exit 2 ;;
esac
xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" \
  -emit-library -static -emit-module -module-name SkyAgentModels -emit-module-path "$b/SkyAgentModels.swiftmodule" \
  Sources/SkyAgentModels/*.swift -o "$b/libSkyAgentModels.a"
if [[ "${1:-}" == flash-steps ]]; then
  kit="$b/step-kit"
  mkdir -p "$kit"
  for unit in SkyAgentPerception:SkyAgentPerception SkyAgentFlashKit:SkyAgentFlash; do
    name=${unit%%:*}
    src=${unit#*:}
    xcrun swiftc -I "$b" -I "$kit" -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
      -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" -enable-testing \
      -emit-library -static -emit-module -module-name "$name" -emit-module-path "$kit/$name.swiftmodule" \
      Sources/"$src"/*.swift -o "$kit/lib$name.a"
  done
  extra=(-I "$kit" -L "$kit" -lSkyAgentFlashKit -lSkyAgentPerception)
fi
xcrun swiftc -I "$b" -L "$b" -lSkyAgentModels -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
  -swift-version 5 -parse-as-library -module-cache-path "$b/ModuleCache" \
  Sources/ActionLab/Actions.swift Sources/ActionLab/SessionBoard.swift Sources/SkyAgentSession/*.swift ${extra[@]+"${extra[@]}"} "$entry" -o "$b/${1:-demo}"
if [[ "${1:-demo}" == interactive ]]; then exec "$b/interactive" --interactive; fi
exec ${runner[@]+"${runner[@]}"} "$b/${1:-demo}"
