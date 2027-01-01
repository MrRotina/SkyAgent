import Foundation
import CoreGraphics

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

    // Retain only a completed memory receipt. A hard stop clears it, so this
    // cannot reopen a cancelled, in-flight or externally delivered command.
    public func suspendAfterReceipt(_ approval: UUID, revision: UInt64) -> Bool {
        guard phase == .review, token == approval, !draining, released, submitted == nil,
              !verified.isEmpty, verified.count < actions.count,
              let receipt = lastReceipt, receipt.board == source, receipt.revision == revision,
              boardRevision == revision, receipt.step == verified.last else { return false }
        lab.cancel(emergency: false)
        phase = .stopped
        return released && token == nil
    }

    public func reviewRemainder(after receipt: Receipt, next: ReviewedStep) -> UUID? {
        guard phase == .stopped, !draining, released, submitted == nil, token == nil,
              receipt == lastReceipt, receipt.board == source, receipt.revision == boardRevision,
              verified.count < actions.count, lab.observationValid() else { return nil }
        prepare()
        guard let fresh = token, matches(next, approval: fresh, revision: receipt.revision)
        else { stop(); return nil }
        return fresh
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
    private var host: (WorkspaceActuator, WorkspaceCommand)?
    public var releaseConfirmed: Bool { owner.released && (host?.0.released ?? true) }
    public var needsReconciliation: Bool {
        outcome == .uncertain || outcome == .awaitingReceipt || outcome == .awaitingObservation || !releaseConfirmed
    }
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
            guard step.allowed(by: ReviewedTool.isolatedFixture), revision == 0 else { return nil }
        }
        guard step.allowed(by: ReviewedTool.memory), observation.sequence > 0, revision < UInt64.max,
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

    /// Internal only. A future independent signed adapter must bind the
    /// operator-reviewed geometry and focus to its own single-use grant.
    @discardableResult func submitWorkspace(_ actuator: WorkspaceActuator, bounds: CGRect,
                                            geometry: UUID, focus: UUID) -> Bool {
        guard outcome == .prepared, host == nil else { return false }
        guard case .workspace = observation.scope, step.allowed(by: ReviewedTool.workspaceSystem),
              valid, owner.matches(step, approval: approval, revision: revision),
              owner.confirm(approval), outcome == .prepared else { fail(.refused); return false }
        let cmd = WorkspaceCommand(board: board, revision: revision, approval: approval, frame: observation,
                                   step: step, bounds: bounds, geometry: geometry, focus: focus, expires: started + 3)
        host = (actuator, cmd)
        outcome = .awaitingReceipt
        let result = actuator.submit(cmd) { self.outcome == .awaitingReceipt && self.valid }
        guard outcome == .awaitingReceipt else { return false }
        guard result == .awaitingReceipt else { fail(result); return false }
        return true
    }

    public func pollReceipt() {
        guard let (actuator, cmd) = host else { pollMemory(); return }
        guard outcome == .awaitingReceipt else { return }
        guard valid else { fail(.uncertain); return }
        let result = actuator.poll(cmd)
        guard outcome == .awaitingReceipt, result != .awaitingReceipt else { return }
        guard result == .awaitingObservation && releaseConfirmed else { fail(.uncertain); return }
        acknowledgedAt = now()
        outcome = .awaitingObservation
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
        guard host == nil, outcome == .awaitingReceipt else { return }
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
              releaseConfirmed, host != nil || (owner.lastReceipt?.approval == approval && owner.boardRevision == revision + 1),
              let ack = acknowledgedAt, (0...2).contains(now().timeIntervalSince(next.timestamp)) else {
            fail(.uncertain); return outcome
        }
        guard next.sequence > observation.sequence, next.timestamp > ack,
              next.timestamp > observation.timestamp else { return outcome }
        if let (actuator, cmd) = host {
            guard actuator.verify(cmd, frame: next) else { fail(.uncertain); return outcome }
            // Retire the review without advancing the simulated board.
            owner.stop()
        }
        if outcome == .awaitingObservation { outcome = .verified }
        return outcome
    }

    private func fail(_ reason: Outcome) {
        guard outcome != .stopped && outcome != .verified else { return }
        outcome = reason
        host?.0.stop()
        owner.stop()
    }

    public func stop() {
        if outcome == .refused || outcome == .uncertain {
            if !releaseConfirmed { host?.0.stop() }
            return
        }
        // Stopping cannot turn unknown delivery into a safe refusal.
        if host != nil && needsReconciliation { fail(.uncertain) }
        else { fail(.stopped) }
    }
}

/// A capability describes a command shape. It never grants permission to post it.
public enum ReviewedTool: String, CaseIterable, Sendable {
    case click, scroll, type, shiftRight
    public var name: String {
        switch self {
        case .click: return "点击"
        case .scroll: return "滚动"
        case .type: return "输入样本"
        case .shiftRight: return "Shift + →"
        }
    }
    public static let memory: Set<Self> = [.click, .scroll, .type, .shiftRight]
    public static let isolatedFixture: Set<Self> = [.click]
    // Requires its own signed endpoint, foreground attestation and action grants.
    // A ClickTarget preflight can never populate this set.
    public static let workspaceSystem: Set<Self> = []
}

extension BoardTask.ReviewedStep {
    public var tool: ReviewedTool {
        switch self {
        case .click: return .click
        case .scroll: return .scroll
        case .sample: return .type
        case .shiftRight: return .shiftRight
        }
    }

    public func allowed(by tools: Set<ReviewedTool>) -> Bool {
        guard tools.contains(tool) else { return false }
        switch self {
        case let .click(x, y): return (0..<320).contains(x) && (0..<160).contains(y)
        case let .scroll(x, y, n):
            return (0..<320).contains(x) && (0..<160).contains(y) && (-8...8).contains(n) && n != 0
        case .sample(let value): return value == "A" || value == "B"
        case .shiftRight(let ms): return ms == 100
        }
    }
}

/// Future signed workspace endpoint. It has no adapter to the mouse-only
/// ClickTarget pipe. A port must independently enforce the request at delivery,
/// expire held input locally and support idempotent request-scoped release.
@MainActor protocol WorkspacePort: AnyObject {
    func snapshot(for request: WorkspaceCommand) -> WorkspaceTarget?
    func consumeGrant(for request: WorkspaceCommand) -> Bool
    func begin(_ request: WorkspaceCommand) throws
    func release(_ request: WorkspaceCommand) -> Bool
    func receipt(for request: WorkspaceCommand) -> WorkspaceAck?
    func effect(for request: WorkspaceCommand, observation: ReviewedDispatch.Observation) -> WorkspaceEffect?
}

struct WorkspaceCommand: Equatable {
    let nonce = UUID()
    let board: UUID
    let revision: UInt64
    let approval: UUID
    let frame: ReviewedDispatch.Observation
    let step: BoardTask.ReviewedStep
    let bounds: CGRect
    let geometry: UUID
    let focus: UUID
    let expires: TimeInterval
}

struct WorkspaceTarget {
    let observation: ReviewedDispatch.Observation
    let geometry, focus: UUID
    let bounds: CGRect
    let independentIdentity, foreground, unobstructed, trusted, editable, protectedField: Bool
    let grants: Set<ReviewedTool>
}

struct WorkspaceAck {
    let command: WorkspaceCommand
    let count: Int
    let released: Bool
}

/// Derived by a trusted observer from the post-ACK frame, not model text.
struct WorkspaceEffect {
    let nonce: UUID
    let frame: ReviewedDispatch.Observation
    enum Change {
        case mark(previous: UInt64, current: UInt64, x: Int, y: Int)
        case scroll(previousLine: Int, currentLine: Int)
        case insertion(previousLength: Int, currentLength: Int, matchedSample: Bool)
        case selection(anchor: Int, before: Int, after: Int, modifiersReleased: Bool)
    }
    let change: Change

    func verifies(_ step: BoardTask.ReviewedStep) -> Bool {
        switch (step, change) {
        case let (.click(x,y), .mark(a,b,u,v)):
            return a < UInt64.max && b == a + 1 && x == u && y == v
        case let (.scroll(_,_,n), .scroll(a,b)):
            let (delta, overflow) = b.subtractingReportingOverflow(a)
            return !overflow && n == delta
        case let (.sample(value), .insertion(a,b,match)):
            return match && a >= 0 && a <= Int.max - value.count && b == a + value.count
        case let (.shiftRight(ms), .selection(anchor,a,b,released)):
            return ms == 100 && released && anchor == a && a >= 0 && a < Int.max && b == a + 1
        default: return false
        }
    }
}

@MainActor final class WorkspaceActuator {
    private let port: WorkspacePort
    private let now: () -> Date
    private let clock: () -> TimeInterval
    private var pending: WorkspaceCommand?
    private var lastStart: TimeInterval?
    private var used = Set<UUID>()
    private var releaseAt: TimeInterval?
    private var watchdog: Task<Void, Never>?
    private(set) var locked = false
    private(set) var released = true

    init(port: WorkspacePort, now: @escaping () -> Date = Date.init,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.port = port
        self.now = now
        self.clock = clock
    }

    private func permits(_ cmd: WorkspaceCommand, before: Bool) -> Bool {
        guard !locked, !Task.isCancelled, pending == cmd,
              case .workspace(let pid, let number) = cmd.frame.scope, pid > 1, number > 0,
              cmd.step.allowed(by: ReviewedTool.workspaceSystem),
              let target = port.snapshot(for: cmd), target.independentIdentity, target.foreground,
              target.unobstructed, target.trusted, target.grants.contains(cmd.step.tool),
              target.bounds == cmd.bounds, target.geometry == cmd.geometry,
              target.focus == cmd.focus, target.observation.scope == cmd.frame.scope,
              target.observation.generation == cmd.frame.generation,
              target.observation.sequence >= cmd.frame.sequence,
              target.observation.timestamp >= cmd.frame.timestamp,
              (0...1).contains(now().timeIntervalSince(target.observation.timestamp)),
              !before || target.observation == cmd.frame,
              !locked, pending == cmd, clock() < cmd.expires else { return false }
        switch cmd.step {
        case .sample, .shiftRight: return target.editable && !target.protectedField
        case .scroll, .click: return true
        }
    }

    // Refusal before begin is distinguishable from an uncertain delivery.
    func submit(_ cmd: WorkspaceCommand, current: () -> Bool) -> ReviewedDispatch.Outcome {
        let start = clock()
        guard !locked, pending == nil, released, used.count < 8,
              lastStart.map({ start - $0 >= 0.5 }) ?? true,
              cmd.bounds.width > 0, cmd.bounds.height > 0,
              [cmd.bounds.minX, cmd.bounds.minY, cmd.bounds.maxX, cmd.bounds.maxY].allSatisfy({ $0.isFinite }),
              cmd.expires > start, cmd.expires <= start + 3, used.insert(cmd.approval).inserted
        else { return .refused }
        pending = cmd
        guard permits(cmd, before: true), current(), port.consumeGrant(for: cmd),
              current(), permits(cmd, before: true) else { pending = nil; return .refused }
        lastStart = clock()
        released = false
        if case let .shiftRight(ms) = cmd.step { releaseAt = clock() + Double(ms) / 1000 }
        do { try port.begin(cmd) } catch { stop(); return .uncertain }
        guard pending == cmd, !locked else { stop(); return .uncertain }
        if releaseAt == nil && !release(cmd) { stop(); return .uncertain }
        // Keep release ownership even if the requesting view disappears.
        // Bound lifetime independently of injected clocks and cancellation.
        let cutoff = ProcessInfo.processInfo.systemUptime + 3
        watchdog = Task { @MainActor [self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000)
                guard !Task.isCancelled, pending == cmd else { return }
                let actuator = self
                guard ProcessInfo.processInfo.systemUptime < cutoff else { stop(); return }
                guard actuator.permits(cmd, before: false) else { actuator.stop(); return }
                if let due = actuator.releaseAt, actuator.clock() >= due {
                    guard actuator.release(cmd) else { actuator.stop(); return }
                }
            }
        }
        return .awaitingReceipt
    }

    private func release(_ cmd: WorkspaceCommand) -> Bool {
        releaseAt = nil
        if !released { released = port.release(cmd) }
        return released
    }

    func poll(_ cmd: WorkspaceCommand) -> ReviewedDispatch.Outcome {
        guard permits(cmd, before: false) else { stop(); return .uncertain }
        guard released, let ack = port.receipt(for: cmd) else { return .awaitingReceipt }
        guard ack.command == cmd, ack.count == 1, ack.released, pending == cmd, !locked
        else { stop(); return .uncertain }
        return .awaitingObservation
    }

    func verify(_ cmd: WorkspaceCommand, frame: ReviewedDispatch.Observation) -> Bool {
        guard permits(cmd, before: false), released, let effect = port.effect(for: cmd, observation: frame),
              effect.frame == frame, effect.nonce == cmd.nonce, effect.verifies(cmd.step),
              permits(cmd, before: false) else { stop(); return false }
        watchdog?.cancel()
        watchdog = nil
        pending = nil
        return true
    }

    func stop() {
        locked = true
        watchdog?.cancel()
        watchdog = nil
        guard let cmd = pending else { return }
        pending = nil
        if !release(cmd) { pending = cmd }
    }
}
