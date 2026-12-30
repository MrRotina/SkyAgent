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

    public func revoke() { revoked = true }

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
