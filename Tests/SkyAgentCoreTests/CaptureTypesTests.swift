import XCTest

final class CaptureTypesTests: XCTestCase {
    func testConfigurationLimitsAndDefaults() throws { try CaptureChecks.configuration() }
    func testLatestWinsAndOnlyOneFrameIsRetained() throws { try CaptureChecks.latestWins() }
    func testResetClearsState() throws { try CaptureChecks.reset() }
    func testMetricsInitializeAtZero() throws { try CaptureChecks.metrics() }
    func testConcurrentPublication() throws { try CaptureChecks.concurrentPublish() }
}
