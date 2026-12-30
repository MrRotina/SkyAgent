#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation

/// A color ordering observed on a dedicated helper. Never holds image data.
@MainActor public final class MarkerLease {
    public let redLeft: Bool
    private let epoch: UUID
    private let attached: @MainActor () -> Bool
    private var arrival: TimeInterval
    private var revoked = false

    public init(epoch: UUID, redLeft: Bool, arrival: TimeInterval, attached: @escaping @MainActor () -> Bool) {
        self.epoch = epoch
        self.redLeft = redLeft
        self.arrival = arrival
        self.attached = attached
    }

    private var used = false
    private weak var pending: ProposalReview?

    public func revoke() {
        guard !revoked else { return }
        revoked = true
        pending?.stop()
    }

    public func valid(_ now: TimeInterval) -> Bool {
        if !revoked && (!attached() || !(0...2).contains(now - arrival)) { revoke() }
        return !revoked
    }

    public func observe(epoch: UUID, redLeft: Bool?, arrival: TimeInterval, now: TimeInterval) {
        guard valid(now), self.epoch == epoch, self.redLeft == redLeft,
              arrival > self.arrival, arrival <= now else { revoke(); return }
        self.arrival = arrival
    }
}

public typealias MarkerSource = @MainActor () -> MarkerLease?

extension MarkerLease {
    /// The original sample fixes the side. Subsequent frames can only veto it.
    public func stage(_ goal: String, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                      preview: (Int, Int, Int?) -> Void) -> ProposalReview? {
        guard !used, valid(clock()) else { return nil }
        used = true
        let board = BoardTask(clock: clock)
        let image = VisualFixture(source: board.boardID, time: arrival, mirrored: !redLeft)
        let item = ProposalReview(goal: goal, frame: image, board: board, clock: clock,
                                  attached: { [self] in valid(clock()) }, preview: preview)
        pending = item
        return item
    }
}
