import Foundation
import CoreGraphics

/// Narrow snapshot of the app-owned helper. Never enumerate or fall back to other sources.
@MainActor final class SyntheticPairFeed {
    struct Snapshot {
        let epoch: UUID
        let window: String
        let image: CGImage
        let timestamp: Date
        let arrival: TimeInterval

        init?(running: Bool, helperActive: Bool, helperID: String?, selectedID: String,
              epoch: UUID, image: CGImage, timestamp: Date, arrival: TimeInterval) {
            guard running, helperActive, helperID == selectedID, selectedID.hasPrefix("window:"),
                  [640, 960].contains(image.width), image.width * 9 == image.height * 16 else { return nil }
            self.epoch = epoch
            window = selectedID
            self.image = image
            self.timestamp = timestamp
            self.arrival = arrival
        }

        var fresh: Bool {
            (0...2).contains(Date().timeIntervalSince(timestamp)) &&
                (0...2).contains(ProcessInfo.processInfo.systemUptime - arrival)
        }
    }

    let epoch: UUID
    let window: String
    private let read: @MainActor () -> Snapshot?
    private var last: (Date, TimeInterval)
    private(set) var revoked = false

    init?(read: @escaping @MainActor () -> Snapshot?) {
        guard let initial = read(), initial.fresh else { return nil }
        epoch = initial.epoch
        window = initial.window
        last = (initial.timestamp, initial.arrival)
        self.read = read
    }

    private var onRevoke: (() -> Void)?

    func bindOnce(_ cancel: @escaping () -> Void) -> Bool {
        guard !revoked, onRevoke == nil else { return false }
        onRevoke = cancel
        return true
    }

    func revoke() {
        guard !revoked else { return }
        revoked = true
        let cancel = onRevoke
        onRevoke = nil
        cancel?()
    }

    func current() -> Snapshot? {
        guard !revoked, let value = read(), value.epoch == epoch, value.window == window,
              value.fresh, value.timestamp >= last.0, value.arrival >= last.1 else {
            revoke()
            return nil
        }
        last = (value.timestamp, value.arrival)
        return value
    }
}

/// A replacement invalidates the previous review even when the new feed fails to open.
@MainActor final class PairReviewSlot {
    private weak var active: SyntheticPairFeed?

    func replace(_ read: @escaping @MainActor () -> SyntheticPairFeed.Snapshot?) -> SyntheticPairFeed? {
        revoke()
        let next = SyntheticPairFeed(read: read)
        active = next
        return next
    }

    func revoke() {
        active?.revoke()
        active = nil
    }
}
