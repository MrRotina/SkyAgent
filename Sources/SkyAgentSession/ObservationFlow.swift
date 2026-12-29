import Foundation

/// One reviewed source per instance. Create a new instance after stop or reconnect.
@MainActor final class ObservationFlow {
    struct Sample: Equatable {
        let generation: UUID
        let epoch: UUID
        let sequence: UInt64
        let timestamp: Date
        let changes: Int
    }

    let generation = UUID()
    private let epoch: UUID
    private let clock: () -> Date
    private var newest: Date?
    private var sequence: UInt64 = 0
    private(set) var stopped = false
    private(set) var waiting: Sample?
    private(set) var active: Sample?
    private(set) var overwritten = 0
    private(set) var expired = 0
    private(set) var accepted = 0

    init(epoch: UUID, clock: @escaping () -> Date = Date.init) {
        self.epoch = epoch
        self.clock = clock
    }

    private func fresh(_ stamp: Date) -> Bool {
        (0...2).contains(clock().timeIntervalSince(stamp))
    }

    @discardableResult func offer(_ reading: SyntheticReading, generation token: UUID) -> Bool {
        guard !stopped, token == generation, reading.epoch == epoch,
              (0...64).contains(reading.changes), sequence < UInt64.max,
              newest.map({ reading.timestamp > $0 }) ?? true else { return false }
        guard fresh(reading.timestamp) else { expired += 1; return false }
        newest = reading.timestamp
        sequence += 1
        if waiting != nil { overwritten += 1 }
        waiting = Sample(generation: generation, epoch: epoch, sequence: sequence,
                         timestamp: reading.timestamp, changes: reading.changes)
        return true
    }

    func take() -> Sample? {
        guard !stopped, active == nil, let sample = waiting else { return nil }
        waiting = nil
        guard fresh(sample.timestamp) else { expired += 1; return nil }
        active = sample
        return sample
    }

    /// Caller must match the exact response envelope before completing a sample.
    func finish(_ sample: Sample) -> Bool {
        guard !stopped, active == sample else { return false }
        active = nil
        guard fresh(sample.timestamp) else { expired += 1; return false }
        accepted += 1
        return true
    }

    func stop() {
        stopped = true
        waiting = nil
        active = nil
    }
}
