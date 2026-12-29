import Foundation

/// Aggregate metadata from the current app-owned fixture. No pixel or text fields.
public struct SyntheticReading {
    let epoch: UUID
    let timestamp: Date
    let changes: Int
    public init(epoch: UUID, timestamp: Date, changes: Int) {
        self.epoch = epoch
        self.timestamp = timestamp
        self.changes = changes
    }
    var fresh: Bool { (0...2).contains(Date().timeIntervalSince(timestamp)) && (0...64).contains(changes) }
}

public typealias SyntheticFeed = @MainActor () -> SyntheticReading?
