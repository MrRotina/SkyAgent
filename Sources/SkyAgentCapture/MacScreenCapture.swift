import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import SkyAgentCore

public struct PreviewFrame {
    public let image: CGImage
    public let capturedAt: Date
}

@MainActor
public final class MacScreenCapture {
    public var onRuntimeError: ((String) -> Void)?

    private var session: Session?
    private var latestSessionID: UUID?
    private var stoppedMetrics = CaptureMetrics()

    public init() {}

    public func start(configuration: CaptureConfiguration) async throws {
        guard session == nil else { throw CaptureError.sessionBusy }

        let candidate = Session()
        session = candidate
        latestSessionID = candidate.id
        stoppedMetrics = CaptureMetrics()
        let startTask = Task { try await configureAndStart(candidate, configuration: configuration) }
        candidate.startTask = startTask

        do {
            try await startTask.value
            try Task.checkCancellation()
            guard candidate.stopTask == nil else { throw CancellationError() }
        } catch {
            await stop(candidate)
            throw error
        }
    }

    public func stop() async {
        if let session {
            await stop(session)
        }
    }

    public func takeLatestFrame() -> PreviewFrame? {
        session?.output?.takeLatestFrame()
    }

    public func metrics() -> CaptureMetrics {
        session?.output?.metrics() ?? stoppedMetrics
    }

    private func configureAndStart(_ session: Session, configuration: CaptureConfiguration) async throws {
        guard session.stopTask == nil else { throw CancellationError() }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw CaptureError.permissionDenied
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard session.stopTask == nil else { throw CancellationError() }
        let mainDisplayID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainDisplayID }) else {
            throw CaptureError.mainDisplayUnavailable
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let ownApplications = content.applications.filter { $0.processID == currentPID }
        guard !ownApplications.isEmpty else { throw CaptureError.applicationExclusionUnavailable }

        let filter = SCContentFilter(display: display, excludingApplications: ownApplications, exceptingWindows: [])
        let nativeWidth = max(1, CGDisplayPixelsWide(mainDisplayID))
        let nativeHeight = max(1, CGDisplayPixelsHigh(mainDisplayID))
        let width = min(nativeWidth, configuration.maximumWidth)
        let settings = SCStreamConfiguration()
        settings.width = width
        settings.height = max(1, Int((Double(width) * Double(nativeHeight) / Double(nativeWidth)).rounded()))
        settings.minimumFrameInterval = CMTime(value: 1, timescale: Int32(configuration.framesPerSecond))
        settings.queueDepth = 3
        settings.pixelFormat = kCVPixelFormatType_32BGRA
        settings.capturesAudio = false

        let sessionID = session.id
        let output = FrameOutput { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self, let current = self.session, current.id == sessionID, current.stopTask == nil else {
                    return
                }
                await self.stop(current)
                if self.latestSessionID == sessionID {
                    self.onRuntimeError?(message)
                }
            }
        }
        let stream = SCStream(filter: filter, configuration: settings, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        session.output = output
        session.stream = stream
        try await stream.startCapture()
        session.didStart = true
    }

    private func stop(_ candidate: Session) async {
        if let existingStop = candidate.stopTask {
            await existingStop.value
            return
        }
        guard session === candidate else { return }

        candidate.output?.close()
        let task = Task {
            // If Stop arrives during an async start, stop the stream immediately after start settles.
            _ = await candidate.startTask?.result
            if let stream = candidate.stream, let output = candidate.output {
                if candidate.didStart {
                    try? await stream.stopCapture()
                }
                try? stream.removeStreamOutput(output, type: .screen)
                await output.drain()
                stoppedMetrics = output.metrics()
            }
            candidate.stream = nil
            candidate.output = nil
            candidate.startTask = nil
            session = nil
        }
        candidate.stopTask = task
        await task.value
    }

    private final class Session {
        let id = UUID()
        var startTask: Task<Void, Error>?
        var stopTask: Task<Void, Never>?
        var stream: SCStream?
        var output: FrameOutput?
        var didStart = false
    }
}

private enum CaptureError: LocalizedError {
    case sessionBusy
    case permissionDenied
    case mainDisplayUnavailable
    case applicationExclusionUnavailable

    var errorDescription: String? {
        switch self {
        case .sessionBusy:
            return "已有采集会话正在启动、运行或停止。"
        case .permissionDenied:
            return "未取得屏幕录制权限。请在系统设置的「隐私与安全性」中授权 SkyAgent，必要时重新打开应用。"
        case .mainDisplayUnavailable:
            return "ScreenCaptureKit 未找到主显示器。"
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
    private var receivedFrames: UInt64 = 0
    private var conversionFailures: UInt64 = 0
    private var arrivals: [TimeInterval] = []
    private var width = 0
    private var height = 0

    init(onError: @escaping @Sendable (String) -> Void) {
        self.onError = onError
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
                conversionFailures += 1
                return
            }
            mailbox.publish(PreviewFrame(image: image, capturedAt: capturedAt))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        if close() {
            onError(error.localizedDescription)
        }
    }

    func takeLatestFrame() -> PreviewFrame? {
        lock.withLock { mailbox.takeLatest() }
    }

    func metrics() -> CaptureMetrics {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            CaptureMetrics(
                receivedFrames: receivedFrames,
                droppedFrames: mailbox.droppedFrames + conversionFailures,
                framesPerSecond: isOpen ? Double(arrivals.lazy.filter { now - $0 < 1 }.count) : 0,
                width: width,
                height: height
            )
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
