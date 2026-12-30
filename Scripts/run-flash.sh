#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
entry=Sources/FlashCommand/CLI.swift
if [[ "${1:-}" == test ]]; then entry=Tests/Models/FlashChecks.swift; fi
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build="$PWD/build/direct/flash"
mkdir -p "$build/ModuleCache"
flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0
       -swift-version 5 -parse-as-library -module-cache-path "$build/ModuleCache")
xcrun swiftc "${flags[@]}" -emit-module -emit-library -static -module-name SkyAgentModels \
    -emit-module-path "$build/SkyAgentModels.swiftmodule" Sources/SkyAgentModels/*.swift \
    -o "$build/libSkyAgentModels.a"
xcrun swiftc "${flags[@]}" -emit-module -emit-library -static -module-name SkyAgentPerception \
    -emit-module-path "$build/SkyAgentPerception.swiftmodule" Sources/SkyAgentPerception/*.swift -o "$build/libSkyAgentPerception.a"
if [[ "${1:-}" == marker-test ]]; then
    entry=Tests/Models/MarkerChecks.swift
    flags+=(-D MARKER_CHECK Sources/ActionLab/{Actions,SessionBoard}.swift
            Sources/SkyAgentSession/{VisualPlan,ProposalReview,MarkerLease}.swift
            Sources/SkyAgentApp/{SyntheticPairFeed,MarkerStream}.swift)
fi
if [[ "${1:-}" == bridge-test ]]; then entry=Tests/Models/BridgeChecks.swift; fi
if [[ "${1:-}" == desktop-test ]]; then entry=Tests/Models/DesktopChecks.swift; fi
if [[ "${1:-}" == pair-test || "${1:-}" == pair-cli ]]; then
    entry=Tests/Models/PairChecks.swift
    if [[ "$1" == pair-cli ]]; then entry=Sources/FlashPair/PairCLI.swift; shift; fi
    flags+=(-D FLASH_PAIR_FIXTURE Sources/FlashPair/Pair.swift Sources/SkyAgentSession/{FrameBridge,ObservationFlow,SyntheticReading}.swift)
fi
if [[ "${1:-}" == capture-pair-test ]]; then
    entry=Tests/Models/CapturePairChecks.swift
    flags+=(-D CAPTURE_PAIR_CHECK Sources/FlashPair/{Pair,CaptureTrial}.swift Sources/SkyAgentApp/{SyntheticPairFeed,PairReview}.swift
            Sources/SkyAgentSession/{FrameBridge,ObservationFlow,SyntheticReading}.swift)
fi
if [[ "${1:-}" == visual-cli || "${1:-}" == visual-test ]]; then
    entry=Tests/Models/VisualFlashChecks.swift
    if [[ "$1" == visual-cli ]]; then entry=Sources/FlashVisual/VisualCLI.swift; shift; fi
    flags+=(Sources/ActionLab/{Actions,SessionBoard}.swift Sources/SkyAgentSession/{VisualPlan,ProposalReview}.swift
            Sources/FlashVisual/VisualFlash.swift)
fi
if [[ "$entry" == Tests/* || "$entry" == Sources/FlashPair/* || "$entry" == Sources/FlashVisual/* ]]; then
    xcrun swiftc "${flags[@]}" -I "$build" -L "$build" -lSkyAgentModels -lSkyAgentPerception Sources/SkyAgentFlash/*.swift "$entry" -o "$build/$(basename "$entry" .swift)"
else
    xcrun swiftc "${flags[@]}" -I "$build" -emit-module -emit-library -static -module-name SkyAgentFlashKit \
        -emit-module-path "$build/SkyAgentFlashKit.swiftmodule" Sources/SkyAgentFlash/*.swift -o "$build/libSkyAgentFlashKit.a"
    xcrun swiftc "${flags[@]}" -I "$build" -L "$build" -lSkyAgentFlashKit -lSkyAgentModels -lSkyAgentPerception "$entry" -o "$build/CLI"
fi
exec "$build/$(basename "$entry" .swift)" "$@"
