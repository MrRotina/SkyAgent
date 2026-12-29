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

/// A fixed synthetic task. Only the operator console can advance it.
/// Every review is bound to one immutable Lab plan and one mock window.
@MainActor public final class BoardTask {
    public enum Step: String, CaseIterable {
        case click, scroll, typeSample, shiftRight

        fileprivate var action: Action {
            switch self {
            case .click: return .point(x: 160, y: 80)
            case .scroll: return .scroll(x: 160, y: 80, lines: 2)
            case .typeSample: return .typeText("Sample A")
            case .shiftRight: return .chord(.shiftRight, milliseconds: 250)
            }
        }
    }

    public enum Phase: String { case idle, review, ready, pending, failed, stopped, complete }
    private let lab: Lab
    private let source: UUID
    private var steps = [Step]()
    private var revision: UInt64 = 0
    public private(set) var phase = Phase.idle
    public private(set) var verified = [Step]()
    public var token: UUID? { lab.plan?.id }
    public var draining: Bool { lab.running }
    public var released: Bool { lab.board.released }

    public init(current: @escaping @MainActor () -> Bool = { true },
                clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        let executor = MockExecutor(current: current)
        source = executor.target.window
        lab = Lab(executor: executor, clock: clock)
    }

    @discardableResult public func replace(_ newSteps: [Step]) -> Bool {
        guard !lab.running, [.idle, .review, .ready].contains(phase), verified.isEmpty,
              !newSteps.isEmpty, newSteps.count <= 4, Set(newSteps).count == newSteps.count else { return false }
        steps = newSteps
        prepare()
        return true
    }

    private func prepare() {
        revision = lab.board.revision
        lab.propose(steps[verified.count].action)
        phase = lab.plan == nil ? .failed : .review
    }

    @discardableResult public func confirm(_ id: UUID) -> Bool {
        guard phase == .review, id == token else { return false }
        lab.confirm(id)
        phase = .ready
        return true
    }

    @discardableResult public func advance(_ id: UUID) -> Bool {
        guard phase == .ready, let plan = lab.plan, plan.id == id,
              plan.observation.target.window == source, plan.observation.revision == revision,
              plan.action == steps[verified.count].action else { return false }
        phase = .pending
        lab.execute()
        poll()
        return phase != .failed
    }

    public func poll() {
        guard phase == .pending, !lab.running else { return }
        let step = steps[verified.count]
        guard let receipt = lab.audit.last, receipt.failure == nil, receipt.kind == step.action.kind,
              lab.board.revision == revision + 1, released else {
            phase = .failed
            return
        }
        verified.append(step)
        if verified.count == steps.count { phase = .complete }
        else { prepare() }
    }

    public func stop() {
        lab.cancel(emergency: true)
        phase = .stopped
    }

    public func clear() {
        stop()
        guard !lab.running, released else { return }
        lab.reset()
        steps.removeAll()
        verified.removeAll()
        phase = .idle
    }

    public var status: String {
        let done = verified.map { $0.rawValue }.joined(separator: ",")
        let order = steps.map { $0.rawValue }.joined(separator: ",")
        let error = phase == .failed ? (lab.audit.last?.failure?.rawValue ?? "verification") : "-"
        let label = lab.plan?.action.label ?? "-"
        return "board \(phase.rawValue) plan=\(order) verified=\(done) error=\(error) released=\(released) step=\(label) token=\(token?.uuidString ?? "-")"
    }
}
