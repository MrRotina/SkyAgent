import Foundation
import SkyAgentCore

// Shared assertions for native XCTest and the command-line test runner.
enum CaptureCheckError: Error { case failed(String) }

enum CaptureChecks {
    static func expect(_ condition: @autoclosure () -> Bool, _ label: String) throws {
        guard condition() else { throw CaptureCheckError.failed(label) }
    }

    static func configuration() throws {
        try expect(CaptureConfiguration().framesPerSecond == 15, "default FPS")
        try expect(CaptureConfiguration().maximumWidth == 1280, "default width")
        try expect(CaptureConfiguration(framesPerSecond: -10, maximumWidth: 0).framesPerSecond == 1, "minimum FPS")
        try expect(CaptureConfiguration(framesPerSecond: 120, maximumWidth: 10000).maximumWidth == 3840, "maximum width")
    }

    static func latestWins() throws {
        let mailbox = LatestFrameMailbox<Int>()
        for i in 1...10_000 { mailbox.publish(i) }
        try expect(mailbox.droppedFrames == 9_999, "overwrites counted")
        try expect(mailbox.takeLatest() == 10_000, "only latest frame")
        try expect(mailbox.takeLatest() == nil, "no queued frames")
    }

    static func reset() throws {
        let mailbox = LatestFrameMailbox<Int>()
        mailbox.publish(1); mailbox.publish(2)
        mailbox.reset()
        try expect(mailbox.droppedFrames == 0, "drop count reset")
        try expect(mailbox.takeLatest() == nil, "frame cleared")
        mailbox.publish(3)
        try expect(mailbox.takeLatest() == 3, "reuse after reset")
        try expect(mailbox.droppedFrames == 0, "no new overwrites")
    }

    static func metrics() throws {
        try expect(CaptureMetrics().receivedFrames == 0, "initial received count")
        try expect(CaptureMetrics().droppedFrames == 0, "initial dropped count")
        try expect(CaptureMetrics().framesPerSecond == 0, "initial FPS")
    }

    static func concurrentPublish() throws {
        let mailbox = LatestFrameMailbox<Int>()
        DispatchQueue.concurrentPerform(iterations: 2048) { mailbox.publish($0) }
        try expect(mailbox.droppedFrames == 2047, "concurrent writes accounted for")
        try expect(mailbox.takeLatest() != nil, "one publication retained")
        try expect(mailbox.takeLatest() == nil, "bounded after concurrent publishing")
    }

    // Simulate one preview poll per eight arrivals without wall-clock sleeps.
    static func slowConsumer() throws {
        let mailbox = LatestFrameMailbox<Int>()
        for frame in 1...8_000 {
            mailbox.publish(frame)
            if frame % 8 == 0 {
                try expect(mailbox.takeLatest() == frame, "consumer caught up")
                try expect(mailbox.takeLatest() == nil, "no backlog after poll")
                try expect(mailbox.droppedFrames == UInt64(frame / 8 * 7), "exact overwrite count")
            }
        }
    }

    static func sessionMailboxes() throws {
        let old = LatestFrameMailbox<Int>()
        let current = LatestFrameMailbox<Int>()
        old.publish(1)
        old.reset()
        current.publish(2)
        old.publish(3)
        old.publish(4)
        try expect(current.takeLatest() == 2, "late old publication hidden")
        try expect(current.droppedFrames == 0, "isolated drop counters")
        old.publish(5)
        try expect(current.takeLatest() == nil, "no stale preview")
    }

    static func rollingLatency() throws {
        var samples = PreviewLatency(capacity: 20)
        samples.record(milliseconds: 20)
        try expect(samples.p50 == 20 && samples.p95 == 20, "single sample")
        for value in 1...19 { samples.record(milliseconds: Double(value)) }
        try expect(samples.p50 == 10 && samples.p95 == 19, "nearest ranks at exact boundary")
        samples.record(milliseconds: 0)
        try expect(samples.p50 == 9 && samples.p95 == 18, "evict oldest rather than smallest")
        for _ in 1...20 { samples.record(milliseconds: 42) }
        try expect(samples.p50 == 42 && samples.p95 == 42, "window replaced")
    }

    static func invalidLatency() throws {
        var samples = PreviewLatency(capacity: 3)
        for value in [0.0, 7, 21, -1, Double.infinity, -Double.infinity, Double.nan] {
            samples.record(milliseconds: value)
        }
        try expect(samples.p50 == 7 && samples.p95 == 21, "invalid samples ignored")
        samples.record(milliseconds: 3)
        try expect(samples.p50 == 7 && samples.p95 == 21, "invalid samples do not advance window")
    }
}
