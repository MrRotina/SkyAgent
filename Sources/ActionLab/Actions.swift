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
    enum Chord: String { case shiftLeft, shiftRight }
    case scroll(x: Int, y: Int, lines: Int)
    case typeText(String)
    case chord(Chord, milliseconds: Int)
    case clearBoard

    enum Kind: String { case point, hold, scroll, typeText, chord, clearBoard }
    var kind: Kind {
        switch self {
        case .point: return .point
        case .hold: return .hold
        case .scroll: return .scroll
        case .typeText: return .typeText
        case .chord: return .chord
        case .clearBoard: return .clearBoard
        }
    }
    var highRisk: Bool { kind != .point && kind != .hold }
    var label: String {
        switch self {
        case let .point(x, y): return "标记坐标 (\(x), \(y))"
        case let .hold(key, duration): return "模拟按住 \(key.rawValue) 共 \(duration) ms"
        case let .scroll(x, y, lines): return "模拟滚动 (\(x), \(y)) 共 \(lines) 行"
        case let .typeText(text): return "模拟输入（\(text.utf8.prefix(129).count) 字节，内容不写入审计）"
        case let .chord(keys, ms): return "模拟组合键 \(keys.rawValue) 共 \(ms) ms"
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
        guard allowed.width > 0, allowed.height > 0, allowed.application == "SkyAgentActionLab", obs.target == allowed,
              current.target == allowed else { throw Block.target }
        guard obs.revision == current.revision, (0...10).contains(now - obs.time) else { throw Block.stale }
        if let last = lastStart, now - last < 0.5 { throw Block.rate }
        switch plan.action {
        case let .point(x, y):
            guard x >= 0 && x < allowed.width && y >= 0 && y < allowed.height else { throw Block.bounds }
        case let .hold(_, duration):
            guard (20...1500).contains(duration) else { throw Block.duration }
        case let .scroll(x, y, lines):
            guard (0..<allowed.width).contains(x), (0..<allowed.height).contains(y),
                  (-8...8).contains(lines), lines != 0 else { throw Block.bounds }
        case let .typeText(text):
            guard !text.isEmpty, text.utf8.count <= 128, text.unicodeScalars.count <= 48,
                  text.unicodeScalars.allSatisfy({
                      (32...126).contains($0.value) || (0x4E00...0x9FFF).contains($0.value)
                  }), text.contains(where: { $0 != " " }) else { throw Block.forbidden }
        case let .chord(_, duration):
            guard (20...500).contains(duration) else { throw Block.duration }
        case .clearBoard: break
        }
        if plan.action.highRisk && consent != plan.id {
            throw Block.confirmation
        }
    }
}

struct Board: Equatable {
    var x = 0, y = 0, marks = 0
    var taps = 0
    var scrollOffset = 0
    var lastInput = ""
    var heldChord: Action.Chord?
    var lastChord: Action.Chord?
    var released: Bool { held == nil && heldChord == nil }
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
    private let current: @MainActor () -> Bool
    init(current: @escaping @MainActor () -> Bool = { true }) { self.current = current }
    func heartbeat() throws {
        guard current() else { throw Block.stale }
    }
    func start(_ action: Action) throws {
        try heartbeat()
        if case let .hold(key, _) = action { board.held = key }
        if case let .chord(keys, _) = action { board.heldChord = keys }
    }
    func finish(_ action: Action) throws {
        try heartbeat()
        switch action {
        case let .point(x, y):
            board.x = x
            board.y = y
            board.marks += 1
        case let .hold(key, _):
            guard board.held == key else { throw Block.execution }
            board.taps += 1
        case let .scroll(x, y, lines):
            board.x = x
            board.y = y
            board.scrollOffset += lines
        case let .typeText(text): board.lastInput = text
        case let .chord(keys, _):
            guard board.heldChord == keys else { throw Block.execution }
            board.lastChord = keys
        case .clearBoard:
            board = Board(revision: board.revision)
        }
        board.revision += 1
    }
    func releaseAll() {
        board.held = nil
        board.heldChord = nil
    }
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
    var observationValid: () -> Bool = { true }
    private let executor: ActionExecutor
    private let validator: ActionValidator
    private let clock: () -> TimeInterval
    private var task: Task<Void, Never>?
    private var lastStart: TimeInterval?
    // Volatile correlation only. Never include plan identifiers in the audit log.
    private(set) var lastVerifiedID: UUID?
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
        lastVerifiedID = nil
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
                guard observationValid() else { throw Block.stale }
                try executor.start(action)
                board = executor.board
                switch action {
                case let .hold(_, duration), let .chord(_, duration):
                    let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(duration) * 1_000_000
                    while true {
                        let now = DispatchTime.now().uptimeNanoseconds
                        if now >= deadline { break }
                        try await Task.sleep(nanoseconds: min(25_000_000, deadline - now))
                        try Task.checkCancellation()
                        guard observationValid() else { throw Block.stale }
                        try executor.heartbeat()
                    }
                default: break
                }
                try Task.checkCancellation()
                guard ticket == generation, !stopped else { throw Block.cancelled }
                try validator.check(pending, current: observe(), now: clock(), lastStart: nil, consent: approval)
                guard observationValid() else { throw Block.stale }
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
                case let .scroll(x, y, lines):
                    expected.x = x
                    expected.y = y
                    expected.scrollOffset += lines
                case let .typeText(text): expected.lastInput = text
                case let .chord(keys, _): expected.lastChord = keys
                case .clearBoard: expected = Board(revision: before.revision)
                }
                expected.revision += 1
                if board != expected || executor.target != validator.allowed { failure = .verification }
            }
            if !board.released { failure = .verification }
            if failure == .verification || failure == .execution { stopped = true }
            if failure == nil && ticket == generation && !stopped && !Task.isCancelled {
                lastVerifiedID = pending.id
            }
            record(action, failure, from: start)
            running = false
            task = nil
        }
    }

    func cancel(emergency: Bool) {
        if emergency { stopped = true }
        generation = UUID()
        lastVerifiedID = nil
        plan = nil
        consent = nil
        task?.cancel()
        executor.releaseAll()
        board = executor.board
    }
    func reset() {
        guard !running, executor.board.released, executor.target == validator.allowed else { return }
        stopped = false
    }
}
