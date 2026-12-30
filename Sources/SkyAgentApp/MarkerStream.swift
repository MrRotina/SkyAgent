import Foundation
#if !MARKER_CHECK
import SkyAgentSessionKit
import SkyAgentFlashKit
#endif

/// Runs on preview consumption, never in the capture callback. Holds no frame queue.
@MainActor final class MarkerStream {
    typealias Snapshot = SyntheticPairFeed.Snapshot
    private weak var active: MarkerLease?
    private var feed: SyntheticPairFeed?

    func stop() {
        active?.revoke()
        active = nil
        feed?.revoke()
        feed = nil
    }

    func bind(read: @escaping @MainActor () -> Snapshot?,
              losses: @escaping @MainActor () -> UInt64?) -> MarkerLease? {
        stop()
        guard let baseline = losses(), let source = SyntheticPairFeed(read: read),
              let start = source.current(), let left = try? SyntheticPatternCheck.redOnLeft(start.image),
              losses() == baseline else { return nil }
        let width = start.image.width
        let lease = MarkerLease(epoch: start.epoch, redLeft: left, arrival: start.arrival) {
            guard losses() == baseline, let current = source.current() else { return false }
            return current.image.width == width
        }
        feed = source
        active = lease
        return lease
    }

    func poll() {
        guard let lease = active else { stop(); return }
        guard let sample = feed?.current() else {
            lease.revoke(lease.lossCause?() ?? .detached)
            stop()
            return
        }
        lease.observe(epoch: sample.epoch, redLeft: try? SyntheticPatternCheck.redOnLeft(sample.image),
                      arrival: sample.arrival, now: ProcessInfo.processInfo.systemUptime)
    }
}
