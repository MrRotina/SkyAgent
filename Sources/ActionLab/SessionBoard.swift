import Foundation

/// Fixed, in-memory target. No injection point for a native executor or arbitrary actions.
@MainActor public final class SessionBoard {
    private let executor = MockExecutor()
    private var proposal: Plan?
    private var lastStart: TimeInterval?
    private var consumed = false
    public init() {}

    public func reset() {
        executor.releaseAll()
        proposal = nil
        consumed = false
    }

    private func observation() -> Observation {
        Observation(target: executor.target, revision: executor.board.revision,
                    time: ProcessInfo.processInfo.systemUptime)
    }

    public func prepare() {
        guard !consumed else { return }
        proposal = Plan(observation: observation(), action: .point(x: 160, y: 80))
    }

    public func commitCenter() -> Bool {
        guard !consumed, let plan = proposal else { return false }
        proposal = nil
        defer { executor.releaseAll() }
        let before = executor.board
        let current = observation()
        do {
            try ActionValidator(allowed: executor.target).check(plan, current: current, now: current.time,
                                                                lastStart: lastStart, consent: nil)
            consumed = true
            lastStart = current.time
            try executor.authorize(plan)
            try executor.start(plan.action)
            try executor.finish(plan.action)
            var expected = before
            expected.x = 160
            expected.y = 80
            expected.marks += 1
            expected.revision += 1
            return executor.board == expected && executor.board.held == nil
        } catch { return false }
    }
}
