import Combine
import Foundation

/// Built only into capture-pair-test. Official does not conform.
protocol OfflinePairReceiver: FlashTransport {}

@MainActor final class CaptureTrial<Peer: OfflinePairReceiver>: ObservableObject {
    enum State: Equatable { case idle, review(UUID), pending, waiting, complete, stopped }
    @Published private(set) var state = State.idle
    @Published private(set) var preview: SyntheticPairFeed.Snapshot?
    @Published private(set) var verified = 0
    private let feed: SyntheticPairFeed
    private let pair: Pair<Peer>

    init(feed: SyntheticPairFeed, peer: Peer) {
        self.feed = feed
        pair = Pair(peer, epoch: feed.epoch, valid: { feed.current() != nil })
    }

    func freeze() {
        guard state == .idle || state == .waiting else { return }
        guard let snapshot = feed.current() else { stop(); return }
        guard ProcessInfo.processInfo.systemUptime >= pair.next else { return }
        // Changes are not an OCR measurement. This trial carries pixels only.
        let reading = SyntheticReading(epoch: snapshot.epoch, timestamp: snapshot.timestamp, changes: 0)
        let frame = FrameBridge.Frame(image: snapshot.image, reading: reading, generation: pair.bridge.generation)
        guard pair.bridge.offer(frame) else { stop(); return }
        preview = snapshot
        state = .review(frame.id)
    }

    func confirm(_ id: UUID) async {
        guard state == .review(id) else { return }
        guard preview?.fresh == true, feed.current() != nil else { stop(); return }
        state = .pending
        guard await pair.send(id), state == .pending, preview?.fresh == true,
              feed.current() != nil else { stop(); return }
        preview = nil
        verified = pair.accepted
        state = verified == 2 ? .complete : .waiting
        if state == .complete { pair.stop() }
    }

    func stop() {
        pair.stop()
        preview = nil
        state = .stopped
    }
}
