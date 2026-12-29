#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation
import Combine

/// No text, credentials, model commands or system actions cross this boundary.
enum Goal: String { case inspect, compare, mark }
enum Step: String { case sample, classify, compare, mark, summarize }
struct Turn: Equatable {
    let id: UUID
    let goal: Goal
    let index: Int
    let step: Step
}
struct Receipt: Equatable {
    let turn: Turn
    let verified: Bool
    let outcome: Outcome
}
enum SessionFailure: Error { case offline, invalid }
@MainActor protocol SessionProvider {
    func evaluate(_ turn: Turn) async throws -> Receipt
}
struct OfflineProvider: SessionProvider {
    var delayNS: UInt64 = 50_000_000
    func evaluate(_ turn: Turn) async throws -> Receipt {
        try await Task.sleep(nanoseconds: delayNS)
        return Receipt(turn: turn, verified: true, outcome: .expected(turn))
    }
}

@MainActor final class Session: ObservableObject {
    enum Phase: String { case idle, review, ready, pending, paused, disconnected, timedOut, failed, complete, stopped }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var goal: Goal?
    @Published private(set) var evidence: [Receipt] = []
    @Published private(set) var pending: Turn?
    @Published private(set) var steps: [Step] = []
    @Published private(set) var planID = UUID()
    @Published private(set) var restored = 0
    var completed: Int { restored + evidence.count }
    private let board = SessionBoard()
    var canReviewAgain: Bool {
        [.failed, .timedOut].contains(phase) && worker == nil && goal != nil && completed < steps.count
    }
    func reviewAgain() {
        guard canReviewAgain else { return }
        planID = UUID()
        approved = nil
        phase = connected ? .review : .disconnected
    }
    @discardableResult func submit(_ input: String) -> Bool {
        guard phase != .stopped, input.utf8.count <= 64 else { return false }
        let parts = input.split(separator: " ")
        guard let first = parts.first, parts.count <= 2 else { return false }
        let goal: Goal
        switch first {
        case "检查", "inspect": goal = .inspect
        case "比较", "compare": goal = .compare
        case "标记中心", "mark": goal = .mark
        default: return false
        }
        var rounds = 1
        if parts.count == 2 {
            guard goal != .mark, let n = Int(parts[1]), (1...10).contains(n),
                  String(n) == parts[1] else { return false }
            rounds = n
        }
        plan(goal, rounds: rounds)
        return true
    }
    var canSave: Bool {
        goal != .mark && approved == planID && [.ready, .pending, .paused, .disconnected].contains(phase)
    }
    func save(to store: CheckpointStore) throws {
        guard canSave, let goal = goal else { throw CheckpointStore.Failure.unavailable }
        pause()
        try store.save(.init(goal: goal, rounds: steps.count / 2, completed: completed, disconnected: !connected))
    }
    func restore(from store: CheckpointStore) throws -> Bool {
        guard phase == .idle, worker == nil else { throw CheckpointStore.Failure.unavailable }
        guard let snapshot = try store.load() else { return false }
        connected = !snapshot.disconnected
        plan(snapshot.goal, rounds: snapshot.rounds)
        restored = snapshot.completed
        return true
    }
    private var approved: UUID?
    enum Transcript: String { case pause = "暂停", compare = "改为比较", stop = "停止" }
    func simulatedSpeech(_ text: String) {
        switch Transcript(rawValue: text) {
        case .pause: pause()
        case .compare: plan(.compare)
        case .stop: stop()
        case nil: break
        }
    }
    func confirm(_ id: UUID) {
        guard phase == .review, id == planID, connected, worker == nil else { return }
        if steps[completed] == .mark { board.prepare() }
        approved = id
        phase = .ready
    }
    private let timeoutNS: UInt64
    private var deadline: UInt64?
    private var watchdog: Task<Void, Never>?
    private var worker: Task<Void, Never>? { willSet { objectWillChange.send() } }
    @Published private(set) var connected = true
    var draining: Bool { worker != nil && pending == nil }
    private let provider: SessionProvider

    init(provider: SessionProvider, timeoutMS: Int = 5000) {
        self.provider = provider
        timeoutNS = UInt64(max(1, min(timeoutMS, 60_000))) * 1_000_000
    }

    deinit {
        watchdog?.cancel()
        worker?.cancel()
    }

    private func expired(_ turn: Turn) -> Bool {
        guard pending == turn, let limit = deadline else { return true }
        guard DispatchTime.now().uptimeNanoseconds >= limit else { return false }
        invalidate()
        phase = .timedOut
        return true
    }

    func plan(_ goal: Goal, rounds: Int = 1) {
        guard phase != .stopped else { return }
        invalidate()
        planID = UUID()
        approved = nil
        board.reset()
        self.goal = nil
        restored = 0
        evidence.removeAll()
        steps.removeAll()
        guard (1...10).contains(rounds), goal != .mark || rounds == 1 else { phase = .failed; return }
        self.goal = goal
        let middle: Step = goal == .mark ? .mark : (goal == .inspect ? .classify : .compare)
        for _ in 0..<rounds { steps += [.sample, middle] }
        steps.append(.summarize)
        phase = connected ? .review : .disconnected
    }

    @discardableResult func next() -> Bool {
        guard phase == .ready, approved == planID, connected, let goal = goal, worker == nil,
              completed < steps.count else { return false }
        let turn = Turn(id: UUID(), goal: goal, index: completed, step: steps[completed])
        pending = turn
        phase = .pending
        deadline = DispatchTime.now().uptimeNanoseconds + timeoutNS
        watchdog = Task { @MainActor [weak self, timeoutNS] in
            do { try await Task.sleep(nanoseconds: timeoutNS) } catch { return }
            _ = self?.expired(turn)
        }
        worker = Task { @MainActor [weak self, provider] in
            do {
                try Task.checkCancellation()
                guard self?.expired(turn) == false else {
                    self?.finish(turn, error: CancellationError())
                    return
                }
                let receipt = try await provider.evaluate(turn)
                self?.finish(turn, receipt: receipt)
            } catch {
                self?.finish(turn, error: error)
            }
        }
        return true
    }

    private func finish(_ turn: Turn, receipt: Receipt? = nil, error: Error? = nil) {
        worker = nil
        guard !expired(turn), !Task.isCancelled else { return }
        watchdog?.cancel()
        watchdog = nil
        deadline = nil
        pending = nil
        if let error = error, case SessionFailure.offline = error {
            connected = false
            phase = .disconnected
            return
        }
        guard let receipt = receipt, receipt.turn == turn, receipt.verified,
              receipt.outcome == .expected(turn) else {
            phase = .failed
            return
        }
        // Only a verified, live turn can reach the synchronous mock transaction.
        if turn.step == .mark {
            guard approved == planID, turn.goal == .mark, turn.index == 1, completed == 1,
                  board.commitCenter() else { phase = .failed; return }
        }
        evidence.append(receipt)
        if turn.goal == .mark && turn.step == .sample { board.prepare() }
        phase = completed == steps.count ? .complete : .ready
    }

    private func invalidate() {
        watchdog?.cancel()
        watchdog = nil
        deadline = nil
        pending = nil
        worker?.cancel()
    }
    func pause() {
        guard phase == .pending || phase == .ready else { return }
        invalidate()
        phase = .paused
    }
    func connectivity(_ online: Bool) {
        connected = online
        if !online && [.review, .ready, .pending, .paused].contains(phase) {
            invalidate()
            phase = .disconnected
        }
        if online && phase == .disconnected { phase = approved == planID ? .paused : .review }
    }
    func resume() {
        guard connected, approved == planID, phase == .paused, worker == nil else { return }
        phase = .ready
    }
    func stop() { invalidate(); phase = .stopped }
    func clear() {
        invalidate()
        planID = UUID()
        approved = nil
        board.reset()
        goal = nil
        steps.removeAll()
        restored = 0
        evidence.removeAll()
        phase = .idle
    }
}
