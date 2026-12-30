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
    public var boardID: UUID { source }
    private var actions = [Action]()
    private var steps = [Step]()
    private var revision: UInt64 = 0
    public private(set) var phase = Phase.idle
    public private(set) var verified = [Step]()
    public var token: UUID? { lab.plan?.id }
    /// Narrow action vocabulary shared by the reviewed workflow and the lab.
    /// It cannot address a process, request event posting or inject arbitrary keys.
    public enum ReviewedStep: Equatable {
        case click(Int, Int)
        case scroll(Int, Int, Int)
        case sample(String)
        case shiftRight(Int)
    }

    public func matches(_ expected: ReviewedStep, approval: UUID, revision: UInt64) -> Bool {
        guard phase == .review, released, !draining, let pending = lab.plan,
              pending.id == approval, pending.observation.target.window == boardID,
              pending.observation.revision == revision, boardRevision == revision,
              actions.indices.contains(verified.count), actions[verified.count] == pending.action else { return false }
        switch (expected, pending.action) {
        case let (.click(x,y), .point(a,b)): return x == a && y == b
        case let (.scroll(x,y,n), .scroll(a,b,m)): return x == a && y == b && n == m
        case let (.sample(s), .typeText(t)): return ["A","B"].contains(s) && s == t
        case let (.shiftRight(ms), .chord(.shiftRight,duration)): return ms == 100 && ms == duration
        default: return false
        }
    }
    private var submitted: UUID?
    public struct Receipt: Equatable {
        public let approval: UUID
        public let board: UUID
        public let revision: UInt64
        public let step: Step
    }
    public private(set) var lastReceipt: Receipt?
    public var draining: Bool { lab.running }
    public var released: Bool { lab.board.released }
    public var boardRevision: UInt64 { lab.board.revision }
    public var memorySummary: String {
        let b = lab.board
        let sample = ["A", "B"].contains(b.lastInput) ? b.lastInput : "—"
        return "标记 \(b.marks) 次 · 累计滚动 \(b.scrollOffset) 行 · 样本 \(sample)"
    }

    public init(current: @escaping @MainActor () -> Bool = { true },
                clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        let executor = MockExecutor(current: current)
        source = executor.target.window
        lab = Lab(executor: executor, clock: clock)
    }

    @discardableResult public func replace(_ newSteps: [Step]) -> Bool {
        guard !lab.running, [.idle, .review, .ready].contains(phase), verified.isEmpty,
              !newSteps.isEmpty, newSteps.count <= 4, Set(newSteps).count == newSteps.count else { return false }
        lab.observationValid = { true }
        actions = newSteps.map { $0.action }
        steps = newSteps
        prepare()
        return true
    }

    /// Only typed values reach the same reviewed memory executor. Validate the entire
    /// sequence before proposing even its first action.
    public func proposeVisual(board: UUID, x: Int, y: Int, lines: Int, sample: String,
                              milliseconds: Int, current: @escaping () -> Bool) -> Bool {
        guard phase == .idle, !lab.running, source == board, current(),
              (0..<320).contains(x), (0..<160).contains(y), (1...8).contains(lines),
              ["A", "B"].contains(sample), (20...500).contains(milliseconds) else { return false }
        actions = [.point(x: x, y: y), .scroll(x: x, y: y, lines: lines),
                   .typeText(sample), .chord(.shiftRight, milliseconds: milliseconds)]
        steps = Step.allCases
        lab.observationValid = current
        prepare()
        return true
    }

    /// A short visual goal cannot add text or keyboard actions.
    public func proposeMarker(board: UUID, x: Int, y: Int, scroll: Int?,
                              current: @escaping () -> Bool) -> Bool {
        guard phase == .idle, !lab.running, board == source, current(),
              (0..<320).contains(x), (0..<160).contains(y),
              scroll.map({ (1...8).contains($0) }) ?? true else { return false }
        steps = [.click]
        actions = [.point(x: x, y: y)]
        if let lines = scroll {
            steps.append(.scroll)
            actions.append(.scroll(x: x, y: y, lines: lines))
        }
        lab.observationValid = current
        prepare()
        return true
    }

    /// The verified OCR target supplies only the point. Text is a local sample.
    public func proposeEntry(board: UUID, x: Int, y: Int, sample: String, select: Bool,
                             current: @escaping () -> Bool) -> Bool {
        guard phase == .idle, !lab.running, board == source, current(),
              (0..<320).contains(x), (0..<160).contains(y), ["A","B"].contains(sample) else { return false }
        steps = [.click, .typeSample]
        actions = [.point(x: x, y: y), .typeText(sample)]
        if select {
            steps.append(.shiftRight)
            actions.append(.chord(.shiftRight, milliseconds: 100))
        }
        lab.observationValid = current
        prepare()
        return true
    }

    private func prepare() {
        revision = lab.board.revision
        lab.propose(actions[verified.count])
        phase = lab.plan == nil ? .failed : .review
    }

    @discardableResult public func confirm(_ id: UUID) -> Bool {
        guard phase == .review, id == token else { return false }
        guard lab.observationValid() else { stop(); return false }
        lab.confirm(id)
        phase = .ready
        return true
    }

    @discardableResult public func advance(_ id: UUID) -> Bool {
        guard phase == .ready, let plan = lab.plan, plan.id == id,
              plan.observation.target.window == source, plan.observation.revision == revision,
              plan.action == actions[verified.count] else { return false }
        guard lab.observationValid() else { stop(); return false }
        lastReceipt = nil
        submitted = id
        phase = .pending
        lab.execute()
        poll()
        return phase != .failed
    }

    public func poll() {
        guard phase == .pending, !lab.running else { return }
        let step = steps[verified.count]
        defer { submitted = nil }
        guard let id = submitted, id == lab.lastVerifiedID,
              let receipt = lab.audit.last, receipt.failure == nil, receipt.kind == actions[verified.count].kind,
              lab.board.revision == revision + 1, released else {
            phase = .failed
            return
        }
        lastReceipt = Receipt(approval: id, board: source, revision: lab.board.revision, step: step)
        verified.append(step)
        if verified.count == steps.count { phase = .complete }
        else { prepare() }
    }

    public func stop() {
        submitted = nil
        lastReceipt = nil
        lab.cancel(emergency: true)
        phase = .stopped
    }

    public func clear() {
        stop()
        guard !lab.running, released else { return }
        lab.reset()
        actions.removeAll()
        lab.observationValid = { true }
        steps.removeAll()
        verified.removeAll()
        phase = .idle
    }

    public var status: String {
        let done = verified.map { $0.rawValue }.joined(separator: ",")
        let order = steps.map { $0.rawValue }.joined(separator: ",")
        let error = phase == .failed ? (lab.audit.last?.failure?.rawValue ?? "verification") : "-"
        var label = lab.plan?.action.label ?? "-"
        if case let .typeText(value) = lab.plan?.action, ["A", "B"].contains(value) {
            label = "模拟输入样本 " + value
        }
        return "board \(phase.rawValue) plan=\(order) verified=\(done) error=\(error) released=\(released) step=\(label) token=\(token?.uuidString ?? "-")"
    }
}

/// A consumable execution boundary. A board receipt proves a simulated effect
/// only. Other backends must supply their own matching evidence.
@MainActor public final class ReviewedDispatch {
    public enum Outcome: Equatable {
        case prepared, awaitingReceipt, awaitingObservation, verified, refused, uncertain, stopped
    }
    public enum Scope: Equatable {
        case memory
        case workspace(pid: Int32, window: UInt32)
        case clickTarget(pid: Int32, window: UInt32)
    }
    public struct Observation: Equatable {
        public let scope: Scope
        public let generation: UUID
        public let sequence: Int
        public let timestamp: Date
        public init(scope: Scope, generation: UUID, sequence: Int, timestamp: Date) {
            self.scope = scope
            self.generation = generation
            self.sequence = sequence
            self.timestamp = timestamp
        }
    }

    public let observation: Observation
    public let approval: UUID
    public let step: BoardTask.ReviewedStep
    public let revision: UInt64
    public let board: UUID
    public private(set) var outcome = Outcome.prepared
    public private(set) var acknowledgedAt: Date?
    private let owner: BoardTask
    private let now: () -> Date
    private let clock: () -> TimeInterval
    private let started: TimeInterval
    private let fresh: @MainActor () -> Bool

    public init?(_ owner: BoardTask, approval: UUID, step: BoardTask.ReviewedStep,
                 observation: Observation, revision: UInt64,
                 now: @escaping () -> Date = Date.init,
                 clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                 fresh: @escaping @MainActor () -> Bool) {
        switch observation.scope {
        case .memory: break
        case .workspace(let pid, let window), .clickTarget(let pid, let window):
            guard pid > 1, window > 0 else { return nil }
        }
        if case .clickTarget = observation.scope {
            guard case .click = step, revision == 0 else { return nil }
        }
        guard observation.sequence > 0, revision < UInt64.max,
              owner.matches(step, approval: approval, revision: revision),
              (0...1).contains(now().timeIntervalSince(observation.timestamp)), fresh() else { return nil }
        self.owner = owner
        self.approval = approval
        self.step = step
        self.observation = observation
        self.revision = revision
        self.board = owner.boardID
        self.now = now
        self.clock = clock
        self.started = clock()
        self.fresh = fresh
    }

    private var valid: Bool {
        !Task.isCancelled && (0...3).contains(clock() - started) && owner.boardID == board && fresh()
    }

    @discardableResult public func submitMemory() -> Bool {
        guard outcome == .prepared else { return false }
        guard valid, (0...1).contains(now().timeIntervalSince(observation.timestamp)),
              owner.matches(step, approval: approval, revision: revision),
              owner.confirm(approval), outcome == .prepared else {
            fail(.refused); return false
        }
        outcome = .awaitingReceipt
        guard owner.advance(approval), outcome == .awaitingReceipt else {
            fail(.uncertain); return false
        }
        return true
    }

    public func pollMemory() {
        guard outcome == .awaitingReceipt else { return }
        guard valid else { fail(.uncertain); return }
        owner.poll()
        if owner.draining { return }
        let kind: BoardTask.Step
        switch step {
        case .click: kind = .click
        case .scroll: kind = .scroll
        case .sample: kind = .typeSample
        case .shiftRight: kind = .shiftRight
        }
        guard outcome == .awaitingReceipt, let r = owner.lastReceipt, r.step == kind,
              r.approval == approval, r.board == board, r.revision == revision + 1,
              owner.boardRevision == r.revision, owner.released, owner.verified.last == kind,
              owner.phase == .review || owner.phase == .complete else { fail(.uncertain); return }
        acknowledgedAt = now()
        outcome = .awaitingObservation
    }

    public func observe(_ next: Observation, targetMatches: Bool) -> Outcome {
        guard outcome == .awaitingObservation else { return outcome }
        guard valid, targetMatches, observation.scope == next.scope, observation.generation == next.generation,
              owner.released, owner.lastReceipt?.approval == approval, owner.boardRevision == revision + 1,
              let ack = acknowledgedAt, (0...2).contains(now().timeIntervalSince(next.timestamp)) else {
            fail(.uncertain); return outcome
        }
        guard next.sequence > observation.sequence, next.timestamp > ack,
              next.timestamp > observation.timestamp else { return outcome }
        if outcome == .awaitingObservation { outcome = .verified }
        return outcome
    }

    private func fail(_ reason: Outcome) {
        guard outcome != .stopped && outcome != .verified else { return }
        outcome = reason
        owner.stop()
    }

    public func stop() { fail(.stopped) }
}
