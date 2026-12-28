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
}
