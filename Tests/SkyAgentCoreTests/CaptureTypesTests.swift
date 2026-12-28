import XCTest

final class CaptureTypesTests: XCTestCase {
    func testConfigurationLimitsAndDefaults() throws { try CaptureChecks.configuration() }
    func testLatestWinsAndOnlyOneFrameIsRetained() throws { try CaptureChecks.latestWins() }
    func testResetClearsState() throws { try CaptureChecks.reset() }
    func testMetricsInitializeAtZero() throws { try CaptureChecks.metrics() }
    func testConcurrentPublication() throws { try CaptureChecks.concurrentPublish() }
    func testSlowConsumer() throws { try CaptureChecks.slowConsumer() }
    func testSessionMailboxes() throws { try CaptureChecks.sessionMailboxes() }
    func testRollingLatency() throws { try CaptureChecks.rollingLatency() }
    func testInvalidLatency() throws { try CaptureChecks.invalidLatency() }
}
