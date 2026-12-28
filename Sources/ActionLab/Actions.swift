import Foundation
import Combine

struct Target: Equatable {
    let application: String
    let window: UUID
    let width: Int
    let height: Int
}

enum Action: Equatable {
    enum Key: String { case space, left, right }
    case point(x: Int, y: Int)
    case hold(Key, milliseconds: Int)
    case clearBoard

    enum Kind: String { case point, hold, clearBoard }
    var kind: Kind {
        switch self {
        case .point: return .point
        case .hold: return .hold
        case .clearBoard: return .clearBoard
        }
    }
    var highRisk: Bool { kind == .clearBoard }
    var label: String {
        switch self {
        case let .point(x, y): return "标记坐标 (\(x), \(y))"
        case let .hold(key, duration): return "模拟按住 \(key.rawValue) 共 \(duration) ms"
        case .clearBoard: return "清空模拟画板（需单独确认）"
        }
    }
}

struct Observation: Equatable {
    let target: Target
    let revision: UInt64
    let time: TimeInterval
}

struct Plan: Equatable {
    let id = UUID()
    let observation: Observation
    let action: Action
}

enum Block: String, Error {
    case permission, forbidden, obscured
    case target, stale, bounds, duration, rate, confirmation, stopped, busy, verification, execution, cancelled
}

struct ActionValidator {
    let allowed: Target
    func check(_ plan: Plan, current: Observation, now: TimeInterval,
               lastStart: TimeInterval?, consent: UUID?) throws {
        let obs = plan.observation
        guard allowed.application == "SkyAgentActionLab", obs.target == allowed,
              current.target == allowed else { throw Block.target }
        guard obs.revision == current.revision, (0...10).contains(now - obs.time) else { throw Block.stale }
        if let last = lastStart, now - last < 0.5 { throw Block.rate }
        switch plan.action {
        case let .point(x, y):
            guard x >= 0 && x < allowed.width && y >= 0 && y < allowed.height else { throw Block.bounds }
        case let .hold(_, duration):
            guard (20...1500).contains(duration) else { throw Block.duration }
        case .clearBoard:
            guard consent == plan.id else { throw Block.confirmation }
        }
    }
}

struct Board: Equatable {
    var x = 0, y = 0, marks = 0
    var taps = 0
    var held: Action.Key?
    var revision: UInt64 = 0
}

@MainActor protocol ActionExecutor: AnyObject {
    var target: Target { get }
    var board: Board { get }
    func authorize(_ plan: Plan) throws
    func heartbeat() throws
    func start(_ action: Action) throws
    func finish(_ action: Action) throws
    func releaseAll()
}

extension ActionExecutor {
    func authorize(_ plan: Plan) throws {}
    func heartbeat() throws {}
}

// Deliberately no OS event, file, network or model interface.
@MainActor final class MockExecutor: ActionExecutor {
    let target = Target(application: "SkyAgentActionLab", window: UUID(), width: 320, height: 160)
    private(set) var board = Board()
    func start(_ action: Action) throws {
        if case let .hold(key, _) = action { board.held = key }
    }
    func finish(_ action: Action) throws {
        switch action {
        case let .point(x, y):
            board.x = x
            board.y = y
            board.marks += 1
        case let .hold(key, _):
            guard board.held == key else { throw Block.execution }
            board.taps += 1
        case .clearBoard:
            board = Board(revision: board.revision)
        }
        board.revision += 1
    }
    func releaseAll() { board.held = nil }
}

struct Audit {
    let kind: Action.Kind
    let failure: Block?
    let elapsedMS: Int
}

@MainActor final class Lab: ObservableObject {
    @Published private(set) var plan: Plan?
    @Published private(set) var stopped = false
    @Published private(set) var running = false
    @Published private(set) var audit: [Audit] = []
    @Published private(set) var board: Board
    @Published private(set) var consent: UUID?
    private let executor: ActionExecutor
    private let validator: ActionValidator
    private let clock: () -> TimeInterval
    private var task: Task<Void, Never>?
    private var lastStart: TimeInterval?
    private var generation = UUID()

    init(executor: ActionExecutor, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.executor = executor
        self.clock = clock
        validator = ActionValidator(allowed: executor.target)
        board = executor.board
    }

    private func observe() -> Observation {
        Observation(target: executor.target, revision: executor.board.revision, time: clock())
    }
    func propose(_ action: Action) {
        guard !running, !stopped else { return }
        consent = nil
        executor.releaseAll()
        plan = Plan(observation: observe(), action: action)
    }
    func confirm(_ id: UUID) {
        guard !running, !stopped, plan?.id == id, plan?.action.highRisk == true else { return }
        consent = id
    }
    private func record(_ action: Action, _ failure: Block?, from start: TimeInterval) {
        if audit.count >= 32 { audit.removeFirst() }
        audit.append(Audit(kind: action.kind, failure: failure, elapsedMS: Int(max(0, clock() - start) * 1000)))
    }

    func execute() {
        guard let pending = plan, !running, !stopped else { return }
        let start = clock()
        let approval = consent
        plan = nil
        consent = nil
        do {
            try validator.check(pending, current: observe(), now: start, lastStart: lastStart, consent: approval)
        } catch {
            executor.releaseAll()
            record(pending.action, error as? Block ?? .execution, from: start)
            return
        }
        lastStart = start
        running = true
        let ticket = generation
        task = Task { @MainActor in
            let action = pending.action
            let before = executor.board
            var failure: Block?
            do {
                try Task.checkCancellation()
                try validator.check(pending, current: observe(), now: clock(), lastStart: nil, consent: approval)
                try executor.authorize(pending)
                try executor.start(action)
                board = executor.board
                if case let .hold(_, duration) = action {
                    let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(duration) * 1_000_000
                    while true {
                        let now = DispatchTime.now().uptimeNanoseconds
                        if now >= deadline { break }
                        try await Task.sleep(nanoseconds: min(25_000_000, deadline - now))
                        try Task.checkCancellation()
                        try executor.heartbeat()
                    }
                }
                try Task.checkCancellation()
                guard ticket == generation, !stopped else { throw Block.cancelled }
                try validator.check(pending, current: observe(), now: clock(), lastStart: nil, consent: approval)
                try executor.finish(action)
            } catch is CancellationError { failure = .cancelled }
            catch { failure = error as? Block ?? .execution }
            executor.releaseAll()
            board = executor.board
            if failure == nil {
                var expected = before
                switch action {
                case let .point(x, y): expected.x = x; expected.y = y; expected.marks += 1
                case .hold: expected.taps += 1
                case .clearBoard: expected = Board(revision: before.revision)
                }
                expected.revision += 1
                if board != expected || executor.target != validator.allowed { failure = .verification }
            }
            if board.held != nil { failure = .verification }
            if failure == .verification || failure == .execution { stopped = true }
            record(action, failure, from: start)
            running = false
            task = nil
        }
    }

    func cancel(emergency: Bool) {
        if emergency { stopped = true }
        generation = UUID()
        plan = nil
        consent = nil
        task?.cancel()
        executor.releaseAll()
        board = executor.board
    }
    func reset() {
        guard !running, executor.board.held == nil, executor.target == validator.allowed else { return }
        stopped = false
    }
}
