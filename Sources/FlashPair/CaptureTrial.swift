import Foundation

/// Built only into capture-pair-test. Official does not conform.
protocol OfflinePairReceiver: FlashTransport {}

@MainActor private final class CaptureDriver<Peer: OfflinePairReceiver>: OfflinePairDriver {
    private let pair: Pair<Peer>
    var readyAt: TimeInterval { pair.next }
    var estimate: Double { pair.estimate }

    init(feed: SyntheticPairFeed, peer: Peer) {
        pair = Pair(peer, epoch: feed.epoch, valid: { feed.current() != nil })
    }

    func stage(_ snapshot: SyntheticPairFeed.Snapshot) -> UUID? {
        let reading = SyntheticReading(epoch: snapshot.epoch, timestamp: snapshot.timestamp, changes: 0)
        let frame = FrameBridge.Frame(image: snapshot.image, reading: reading, generation: pair.bridge.generation)
        return pair.bridge.offer(frame) ? frame.id : nil
    }

    func verify(_ id: UUID) async -> Bool { await pair.send(id) }
    func cancel() { pair.stop() }
}

extension PairReview {
    convenience init<Peer: OfflinePairReceiver>(feed: SyntheticPairFeed, peer: Peer) {
        self.init(feed: feed, driver: CaptureDriver(feed: feed, peer: peer))
    }
}
