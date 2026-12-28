# M0 architecture

SkyAgent is a native macOS SwiftUI application, not a screenshot macro or a copy of any existing product.
Deployment minimum macOS 13. Package tools version 5.9; Swift 5 language compatibility using Swift 6 CLT.

    ScreenCaptureKit (SCStream, serial callbacks)
        -> local capture pipeline / bounded latest frame
        -> SwiftUI preview (polled independently)
        -> UI metrics (capture FPS, count, overwritten frames, size, timestamp)

M0 includes only local main-display capture and status/preview. It has no cloud provider or executor and cannot operate other apps.
Later stages add source selection, independent perception/model sampling, structured observations, capability negotiation, cancellation and validated actions. Main-display input has no dependency on a model.
Apple capture queue and application mailbox are separate. Video transport capability is not a guarantee of model FPS or action latency. See PROVIDERS.md and ADR/0001-realtime-path.md.
