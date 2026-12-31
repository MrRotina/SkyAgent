import Foundation
import CoreGraphics

public struct TextRegion: Codable, Sendable {
    public let text: String
    public let bounds: CGRect
    public let confidence: Float
}

public struct ScreenObservation: Codable, Sendable {
    public let timestamp: Date
    public let elements: [TextRegion]
    public let changedRegions: [CGRect]
    public let latencyMS: Double
}

public struct PerceptionSnapshot {
    public fileprivate(set) var observation: ScreenObservation?
    public fileprivate(set) var completed = 0
    public fileprivate(set) var replaced = 0
    public fileprivate(set) var failures = 0
    public fileprivate(set) var fps = 0.0
    public init() {}
}

/// One disposable instance per source session. Only the worker touches the detector.
/// The capture thread never waits for recognition or for a consumer to drain output.
public final class PerceptionPipeline: @unchecked Sendable {
    private struct Input {
        let image: CGImage
        let timestamp: Date
        let arrival: Double
    }

    private static let worker = DispatchQueue(label: "SkyAgent.perception", qos: .utility)
    private let lock = NSLock()
    private let filter: PrivacyFilter
    private let reader = VisionReader()
    private let interval: Double
    private var detector = ChangeDetector()
    private var pending: Input?
    private var busy = false
    private var closed = false
    private var next = 0.0
    private var finishes = [Double]()
    private var result = PerceptionSnapshot()
    private let overrideRead: ((CGImage) throws -> [TextRegion])?

    private var refineLocalLabels = false
    private var keepWorkbenchImage = false
    private var workbenchImage: CGImage?

    public func filteredWorkbenchImage(sequence: Int, timestamp: Date) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, keepWorkbenchImage, result.completed == sequence,
              result.observation?.timestamp == timestamp else { return nil }
        return workbenchImage
    }

    public convenience init(rate: Int, masked: [CGRect], refineLocalLabels: Bool = false, keepWorkbenchImage: Bool = false) {
        self.init(rate: rate, masked: masked, read: nil)
        self.refineLocalLabels = refineLocalLabels
        self.keepWorkbenchImage = keepWorkbenchImage
    }

    init(rate: Int, masked: [CGRect], read: ((CGImage) throws -> [TextRegion])?) {
        interval = 1 / Double(min(10, max(1, rate)))
        filter = PrivacyFilter(masked: masked)
        overrideRead = read
    }

    public func offer(_ image: CGImage, timestamp: Date, arrival: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, arrival.isFinite, arrival >= next else { return }
        next = arrival + interval
        if pending != nil { result.replaced += 1 }
        pending = Input(image: image, timestamp: timestamp, arrival: arrival)
        guard !busy else { return }
        busy = true
        Self.worker.async { [weak self] in self?.drain() }
    }

    public func snapshot() -> PerceptionSnapshot {
        lock.lock()
        defer { lock.unlock() }
        var copy = result
        let now = ProcessInfo.processInfo.systemUptime
        copy.fps = Double(finishes.filter { now - $0 < 2 }.count) / 2
        return copy
    }

    public func cancel() {
        lock.lock()
        closed = true
        workbenchImage = nil
        pending = nil
        finishes.removeAll()
        result = PerceptionSnapshot()
        lock.unlock()
        reader.cancel()
    }

    private func take() -> Input? {
        lock.lock()
        defer { lock.unlock() }
        defer { pending = nil }
        if pending == nil { busy = false }
        return pending
    }

    private func drain() {
        while let input = take() {
            var filtered: CGImage?
            let observation: ScreenObservation? = autoreleasepool {
                guard let safe = filter.redact(input.image) else { return nil }
                lock.lock()
                let stopped = closed
                lock.unlock()
                guard !stopped else { return nil }
                do {
                    var items = filter.filter(try (overrideRead ?? reader.read)(safe))
                    if refineLocalLabels && overrideRead == nil {
                        items = try reader.refine(items, in: safe)
                    }
                    if keepWorkbenchImage { filtered = safe }
                    return ScreenObservation(timestamp: input.timestamp,
                        elements: items, changedRegions: detector.changes(safe),
                        latencyMS: max(0, ProcessInfo.processInfo.systemUptime - input.arrival) * 1000)
                } catch { return nil }
            }
            lock.lock()
            defer { lock.unlock() }
            guard !closed else { return }
            workbenchImage = filtered
            result.observation = observation
            if observation != nil {
                result.completed += 1
                let now = ProcessInfo.processInfo.systemUptime
                finishes.removeAll { now - $0 >= 2 }
                if finishes.count >= 32 { finishes.removeFirst() }
                finishes.append(now)
            } else { result.failures += 1 }
        }
    }
}
