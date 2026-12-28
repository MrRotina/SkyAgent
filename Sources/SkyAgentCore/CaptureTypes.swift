import Foundation

/// Configuration of local capture only. It never implies permission to upload.
public struct CaptureConfiguration: Equatable, Sendable {
    public let framesPerSecond: Int
    public let maximumWidth: Int

    public init(framesPerSecond: Int = 15, maximumWidth: Int = 1280) {
        self.framesPerSecond = min(30, max(1, framesPerSecond))
        self.maximumWidth = min(3840, max(320, maximumWidth))
    }
}

/// Distinguishes capture throughput from application-level frame overwrites.
public struct CaptureMetrics: Equatable, Sendable {
    public var receivedFrames: UInt64
    public var droppedFrames: UInt64
    public var overwrites: UInt64 = 0
    public var conversionFailures: UInt64 = 0
    public var framesPerSecond: Double
    public var width: Int
    public var height: Int

    public init(receivedFrames: UInt64 = 0, droppedFrames: UInt64 = 0,
                framesPerSecond: Double = 0, width: Int = 0, height: Int = 0) {
        self.receivedFrames = receivedFrames
        self.droppedFrames = droppedFrames
        self.framesPerSecond = framesPerSecond
        self.width = width
        self.height = height
    }
}

/// Single-element, latest-wins mailbox. Publication and consumption are atomic.
/// The caller is responsible for the thread safety/ownership of Value itself.
public final class LatestFrameMailbox<Value> {
    private let lock = NSLock()
    private var slot: Value?
    private var overwrites: UInt64 = 0

    public init() {}

    public func publish(_ value: Value) {
        lock.lock()
        defer { lock.unlock() }
        if slot != nil { overwrites &+= 1 }
        slot = value
    }

    public func takeLatest() -> Value? {
        lock.lock()
        defer { lock.unlock() }
        let value = slot
        slot = nil
        return value
    }

    public var droppedFrames: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return overwrites
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        slot = nil
        overwrites = 0
    }
}

/// Rolling frame-to-preview age, nearest-rank quantiles in milliseconds.
public struct PreviewLatency {
    private let capacity: Int
    private var values = [Double]()
    private var next = 0
    public init(capacity: Int = 300) { self.capacity = max(1, capacity) }

    public mutating func record(milliseconds value: Double) {
        guard value.isFinite, value >= 0 else { return }
        if values.count < capacity { values.append(value) }
        else { values[next] = value }
        next = (next + 1) % capacity
    }

    private func percentile(_ percent: Int) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[(values.count * percent - 1) / 100]
    }
    public var p50: Double { percentile(50) }
    public var p95: Double { percentile(95) }
}
