import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import SkyAgentCore

public struct CaptureSource: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    fileprivate init(_ display: SCDisplay) {
        id = "display:\(display.displayID)"
        name = "显示器 \(display.displayID) · \(display.width) × \(display.height)"
    }

    fileprivate init?(_ window: SCWindow) {
        guard let app = window.owningApplication,
              app.processID != ProcessInfo.processInfo.processIdentifier,
              window.windowLayer == 0, window.isOnScreen,
              window.frame.width >= 1, window.frame.height >= 1 else { return nil }
        id = "window:\(app.processID):\(window.windowID)"
        name = "窗口 #\(window.windowID) · \(app.applicationName) · \(window.title ?? "")"
    }
}

public struct PreviewFrame {
    public let receivedUptime: Double
    public let image: CGImage
    public let capturedAt: Date
}

@MainActor
public final class MacScreenCapture {
    public var onRuntimeError: ((String) -> Void)?
    public var frameSink: (@Sendable (CGImage, Date, Double) -> Void)?

    private var session: Session?
    private var latestSessionID: UUID?
    private var stoppedMetrics = CaptureMetrics()

    public init() {}

    private func shareableContent() async throws -> SCShareableContent {
        guard CGPreflightScreenCaptureAccess() else { throw CaptureError.permissionDenied }
        return try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    }

    public func sources() async throws -> [CaptureSource] {
        let content = try await shareableContent()
        return content.displays.map { CaptureSource($0) } + content.windows.compactMap { CaptureSource($0) }
    }

    /// Limit the host handoff to a single known source. Never materialize
    /// display choices or unrelated window descriptions in the home model.
    public func clickTargetSource(_ expectedID: String) async throws -> CaptureSource? {
        guard expectedID.hasPrefix("window:") else { return nil }
        let content = try await shareableContent()
        guard let match = content.windows.first(where: { item in
            guard let owner = item.owningApplication else { return false }
            return "window:\(owner.processID):\(item.windowID)" == expectedID
        }), match.title == "SkyAgent Synthetic Click", match.frame.size == CGSize(width: 640, height: 360)
        else { return nil }
        return CaptureSource(match)
    }

    public func start(configuration: CaptureConfiguration, source: CaptureSource) async throws {
        try Task.checkCancellation()
        guard session == nil else { throw CaptureError.sessionBusy }

        let candidate = Session()
        session = candidate
        latestSessionID = candidate.id
        stoppedMetrics = CaptureMetrics()
        let startTask = Task { try await configureAndStart(candidate, configuration: configuration, source: source) }
        candidate.startTask = startTask

        do {
            try await startTask.value
            try Task.checkCancellation()
            guard !candidate.startRevoked, candidate.stopTask == nil else { throw CancellationError() }
        } catch {
            try await stop(candidate)
            throw error
        }
    }

    /// A start already inside SCStream must settle before detach. Close the
    /// consumer immediately and prevent source discovery from starting a stream.
    public func cancelPendingStart() {
        guard let candidate = session else { return }
        candidate.startRevoked = true
        candidate.output?.close()
    }

    public func stop() async throws {
        if let session {
            try await stop(session)
        }
    }

    public func takeLatestFrame() -> PreviewFrame? {
        session?.output?.takeLatestFrame()
    }

    public var openConversionFailures: UInt64? { session?.output?.openConversionFailures }

    public func reviewLosses(for preview: PreviewFrame) -> UInt64? {
        session?.output?.reviewLosses(for: preview)
    }

    public func metrics() -> CaptureMetrics {
        session?.output?.metrics() ?? stoppedMetrics
    }

    private func configureAndStart(_ session: Session, configuration: CaptureConfiguration,
                                   source: CaptureSource) async throws {
        guard !session.startRevoked, session.stopTask == nil else { throw CancellationError() }
        let content = try await shareableContent()
        guard !session.startRevoked, session.stopTask == nil else { throw CancellationError() }
        let filter: SCContentFilter
        let nativeWidth: Int
        let nativeHeight: Int
        if let display = content.displays.first(where: { CaptureSource($0).id == source.id }) {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let own = content.applications.filter { $0.processID == currentPID }
            guard !own.isEmpty else { throw CaptureError.applicationExclusionUnavailable }
            filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            nativeWidth = max(1, CGDisplayPixelsWide(display.displayID))
            nativeHeight = max(1, CGDisplayPixelsHigh(display.displayID))
        } else if let window = content.windows.first(where: { CaptureSource($0) == source }) {
            filter = SCContentFilter(desktopIndependentWindow: window)
            nativeWidth = Int(window.frame.width)
            nativeHeight = Int(window.frame.height)
        } else {
            throw CaptureError.sourceUnavailable
        }
        let width = min(nativeWidth, configuration.maximumWidth)
        let settings = SCStreamConfiguration()
        settings.width = width
        settings.height = max(1, Int((Double(width) * Double(nativeHeight) / Double(nativeWidth)).rounded()))
        settings.minimumFrameInterval = CMTime(value: 1, timescale: Int32(configuration.framesPerSecond))
        settings.queueDepth = 3
        settings.pixelFormat = kCVPixelFormatType_32BGRA
        settings.capturesAudio = false

        let sessionID = session.id
        let output = FrameOutput(sink: frameSink) { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self, let current = self.session, current.id == sessionID, current.stopTask == nil else {
                    return
                }
                await self.fail(current, message: message)
            }
        }
        let stream = SCStream(filter: filter, configuration: settings, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        session.output = output
        session.stream = stream
        try await stream.startCapture()
        session.didStart = true
        guard session.stopTask == nil else { return }
        // A static window may emit no samples. Check identity rather than frame timeout.
        session.monitor = Task { [weak self, weak session] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self else { return }
                    let available = try await self.sources()
                    guard available.contains(where: { $0.id == source.id }) else {
                        throw CaptureError.sourceUnavailable
                    }
                } catch {
                    guard !Task.isCancelled, let self, let session else { return }
                    await self.fail(session, message: error.localizedDescription)
                    return
                }
            }
        }
    }

    private func fail(_ candidate: Session, message: String) async {
        guard session === candidate, candidate.stopTask == nil else { return }
        candidate.output?.close()
        onRuntimeError?(message)
        do {
            try await stop(candidate)
        } catch {
            if latestSessionID == candidate.id {
                onRuntimeError?("\(message) · \(error.localizedDescription)")
            }
        }
    }

    private func stop(_ candidate: Session) async throws {
        if let existingStop = candidate.stopTask {
            try await existingStop.value
            return
        }
        guard session === candidate else { return }

        candidate.monitor?.cancel()
        candidate.monitor = nil
        candidate.output?.close()
        let task = Task<Void, Error> {
            var failures: [String] = []
            // If Stop arrives during an async start, stop the stream immediately after start settles.
            _ = await candidate.startTask?.result
            if let stream = candidate.stream, let output = candidate.output {
                var stopError: NSError?
                if candidate.didStart {
                    do {
                        try await stream.stopCapture()
                        #if CLEANUP_FAULT
                        throw CaptureError.cleanup(["injected-stop"])
                        #endif
                    }
                    catch { stopError = error as NSError }
                }
                do {
                    try stream.removeStreamOutput(output, type: .screen)
                    #if CLEANUP_FAULT
                    throw CaptureError.cleanup(["injected-detach"])
                    #endif
                }
                catch { failures.append("移除输出失败：\(error.localizedDescription)") }
                await output.drain()
                if let error = stopError {
                    // Only the SDK state error with a terminal callback and successful
                    // detach is redundant. Preserve all other failures, including the
                    // original runtime error reported by the delegate.
                    if error.domain != SCStreamErrorDomain || error.code != -3808 ||
                        !output.receivedStop || !failures.isEmpty {
                        failures.append("停止采集失败：\(error.localizedDescription)")
                    }
                }
                stoppedMetrics = output.metrics()
            }
            candidate.stream = nil
            candidate.output = nil
            candidate.startTask = nil
            session = nil
            if !failures.isEmpty { throw CaptureError.cleanup(failures) }
        }
        candidate.stopTask = task
        try await task.value
    }

    private final class Session {
        let id = UUID()
        var startTask: Task<Void, Error>?
        var stopTask: Task<Void, Error>?
        var monitor: Task<Void, Never>?
        var stream: SCStream?
        var output: FrameOutput?
        var didStart = false
        var startRevoked = false
    }
}

private enum CaptureError: LocalizedError {
    case sessionBusy
    case permissionDenied
    case sourceUnavailable
    case cleanup([String])
    case applicationExclusionUnavailable

    var errorDescription: String? {
        switch self {
        case .sessionBusy:
            return "已有采集会话正在启动、运行或停止。"
        case .permissionDenied:
            return "未取得屏幕录制权限。请在系统设置的「隐私与安全性」中授权 SkyAgent，必要时重新打开应用。"
        case .sourceUnavailable:
            return "所选来源已不可用，请刷新来源后重试。"
        case .cleanup(let failures):
            return failures.joined(separator: " · ")
        case .applicationExclusionUnavailable:
            return "无法从采集画面中排除 SkyAgent，请保持主窗口可见后重试。"
        }
    }
}

private final class FrameOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "SkyAgent.screen.capture", qos: .userInitiated)

    // Only the sample queue uses the renderer. Always acquire the state lock before the mailbox's lock.
    private let renderer = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private let mailbox = LatestFrameMailbox<PreviewFrame>()
    private let onError: @Sendable (String) -> Void
    private var isOpen = true
    private var stopped = false
    var receivedStop: Bool { lock.withLock { stopped } }
    private var lastPublished: Double?
    private var lastDelivered: (arrival: Double, losses: UInt64)?
    private var receivedFrames: UInt64 = 0
    private var conversionFailures: UInt64 = 0
    private var arrivals: [TimeInterval] = []
    private var width = 0
    private var height = 0

    private let sink: (@Sendable (CGImage, Date, Double) -> Void)?

    init(sink: (@Sendable (CGImage, Date, Double) -> Void)?, onError: @escaping @Sendable (String) -> Void) {
        self.onError = onError
        self.sink = sink
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer),
              let attachment = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                                as? [[SCStreamFrameInfo: Any]])?.first,
              let statusValue = attachment[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusValue),
              status == .complete || status == .started,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              lock.withLock({ isOpen }) else {
            return
        }

        let arrival = ProcessInfo.processInfo.systemUptime
        let capturedAt = Self.captureDate(displayTime: attachment[.displayTime] as? UInt64)
        let image = autoreleasepool {
            let source = CIImage(cvPixelBuffer: pixelBuffer)
            return renderer.createCGImage(source, from: source.extent)
        }

        lock.withLock {
            guard isOpen else { return }
            receivedFrames += 1
            arrivals.removeAll { arrival - $0 >= 1 }
            if arrivals.count == 240 { arrivals.removeFirst() }
            arrivals.append(arrival)
            width = CVPixelBufferGetWidth(pixelBuffer)
            height = CVPixelBufferGetHeight(pixelBuffer)

            guard let image else {
                lastPublished = nil
                conversionFailures += 1
                return
            }
            lastPublished = arrival
            mailbox.publish(PreviewFrame(receivedUptime: arrival, image: image, capturedAt: capturedAt))
            sink?(image, capturedAt, arrival)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock { stopped = true }
        if close() {
            onError(error.localizedDescription)
        }
    }

    func takeLatestFrame() -> PreviewFrame? {
        lock.withLock {
            guard let frame = mailbox.takeLatest() else { return nil }
            if lastPublished == frame.receivedUptime {
                lastDelivered = (frame.receivedUptime, mailbox.droppedFrames + conversionFailures)
            } else { lastDelivered = nil }
            return frame
        }
    }

    var openConversionFailures: UInt64? { lock.withLock { isOpen ? conversionFailures : nil } }

    func reviewLosses(for preview: PreviewFrame) -> UInt64? {
        lock.withLock {
            guard isOpen, let stamp = lastDelivered, stamp.arrival == preview.receivedUptime,
                  stamp.losses == mailbox.droppedFrames + conversionFailures else { return nil }
            return stamp.losses
        }
    }

    func metrics() -> CaptureMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            var result = CaptureMetrics(
                receivedFrames: receivedFrames,
                droppedFrames: mailbox.droppedFrames + conversionFailures,
                framesPerSecond: isOpen ? Double(arrivals.lazy.filter { now - $0 < 1 }.count) : 0,
                width: width,
                height: height
            )
            result.overwrites = mailbox.droppedFrames
            result.conversionFailures = conversionFailures
            return result
        }
    }

    @discardableResult
    func close() -> Bool {
        lock.withLock {
            guard isOpen else { return false }
            isOpen = false
            // Empty the slot while preserving its overwrite count for the final metrics snapshot.
            _ = mailbox.takeLatest()
            arrivals.removeAll()
            return true
        }
    }

    func drain() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                renderer.clearCaches()
                continuation.resume()
            }
        }
    }

    private static func captureDate(displayTime: UInt64?) -> Date {
        let now = Date()
        guard let displayTime else { return now }

        let observedAt = CMClockGetTime(CMClockGetHostTimeClock())
        let displayedAt = CMClockMakeHostTimeFromSystemUnits(displayTime)
        let age = CMTimeSubtract(observedAt, displayedAt).seconds
        return age.isFinite && age >= 0 ? now.addingTimeInterval(-age) : now
    }
}
