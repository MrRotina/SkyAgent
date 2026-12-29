#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation
import Combine
import SkyAgentModels

/// No text, credentials, model commands or system actions cross this boundary.
enum Goal: String { case inspect, compare, mark }
enum Step: String { case sample, classify, compare, mark, summarize }
struct Turn: Equatable {
    let id: UUID
    let goal: Goal
    let index: Int
    let step: Step
    var changes: Int? = nil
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
    enum Phase: String { case idle, planning, review, ready, pending, paused, disconnected, timedOut, failed, complete, stopped }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var goal: Goal?
    @Published private(set) var evidence: [Receipt] = []
    @Published private(set) var pending: Turn?
    @Published private(set) var steps: [Step] = []
    @Published private(set) var planID = UUID()
    @Published private(set) var restored = 0
    var completed: Int { restored + evidence.count }
    private let board = SessionBoard()
    private var feed: SyntheticFeed?
    private var bound: SyntheticReading?
    private var matched = false
    private var readings: ObservationFlow?
    private var latest: SyntheticReading?
    private var dispatched: SyntheticReading?
    var replacedReadings: Int { readings?.overwritten ?? 0 }

    private func endReadings() {
        readings?.stop()
        readings = nil
        latest = nil
        dispatched = nil
    }

    // Poll only metadata from the already bound fixture. Never mutate the reviewed plan.
    func pollWindow() {
        guard isWindowTask, [.review, .ready, .pending].contains(phase) else { return }
        guard sourceValid else {
            invalidate()
            approved = nil
            phase = .failed
            return
        }
    }
    @Published private(set) var planningMS: Int?
    private var stopTime: UInt64?
    @Published private(set) var stateMS: Double?
    @Published private(set) var drainMS: Double?

    func stoppedViewUpdated() {
        guard phase == .stopped, let start = stopTime, stateMS == nil else { return }
        stateMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    private var sourceValid: Bool {
        guard let feed = feed else { return true }
        guard dispatched?.fresh != false, let start = bound, let current = feed(), current.epoch == start.epoch,
              current.fresh, (0...30).contains(Date().timeIntervalSince(start.timestamp)) else { return false }
        let prior = latest ?? start
        guard current.timestamp >= prior.timestamp else { return false }
        if current.timestamp == prior.timestamp && current.changes != prior.changes { return false }
        if readings == nil { readings = ObservationFlow(epoch: start.epoch) }
        guard let flow = readings else { return false }
        if latest == nil || current.timestamp > prior.timestamp {
            guard flow.offer(current, generation: flow.generation) else { return false }
            latest = current
        }
        return true
    }
    func windowMark(_ source: @escaping SyntheticFeed, matched: Bool = false) {
        guard phase != .stopped else { return }
        plan(.mark, source: source)
        self.matched = matched
    }
    var isWindowTask: Bool { feed != nil }
    var sourceStatus: String {
        guard let sample = bound, let elapsed = planningMS else { return "专用合成窗口 · 需要新鲜变化观察" }
        return (matched ? "云验证通过 · " : "") + "SkyAgent Synthetic · 计划变化块 " + String(sample.changes) + " · 帧到计划 " + String(elapsed) + " ms"
    }
    private let planner: MockProvider
    private var planning: Task<Void, Never>?
    private var rounds = 0
    @Published private(set) var observation: Verdict?
    var modelStatus: String {
        if isWindowTask { return sourceStatus }
        switch observation {
        case .described: return "离线模型 · 合成观察已描述"
        case .changed: return "离线模型 · 合成区域有变化"
        default: return phase == .planning ? "离线模型规划中" : "离线模型"
        }
    }
    // One planning worker. Replacement keeps only the newest intent until the old worker exits.
    private func launchPlan() {
        guard planning == nil, phase == .planning, let goal = goal,
              let intent = OfflinePlan.Intent(rawValue: goal.rawValue) else { return }
        if let source = feed {
            guard connected, let reading = source(), reading.fresh, reading.changes > 0 else {
                phase = .failed
                return
            }
            endReadings()
            bound = reading
        }
        let changes = bound?.changes
        planning = Task { @MainActor [weak self, planner, rounds, planID] in
            let result = try? await planner.propose(ticket: planID, intent: intent, rounds: rounds, changes: changes)
            guard let self = self else { return }
            self.planning = nil
            guard self.phase == .planning else { return }
            guard !Task.isCancelled, planID == self.planID else { self.launchPlan(); return }
            guard self.sourceValid, let result = result, self.accepts(result) else {
                self.phase = .failed
                return
            }
            if let reading = self.bound {
                self.planningMS = Int(Date().timeIntervalSince(reading.timestamp) * 1000)
            }
            self.steps = result.operations.compactMap { Step(rawValue: $0.rawValue) }
            self.observation = result.observation
            self.phase = self.connected ? .review : .disconnected
        }
    }
    func accepts(_ result: OfflinePlan) -> Bool {
        guard let goal = goal, result.ticket == planID, result.intent.rawValue == goal.rawValue,
              result.observation == (goal == .compare || isWindowTask ? .changed : .described),
              (1...10).contains(rounds), goal != .mark || rounds == 1,
              result.operations.count == rounds * 2 + 1, result.operations.last == .summarize,
              completed < result.operations.count else { return false }
        let expected: OfflinePlan.Operation = goal == .inspect ? .classify : (goal == .mark ? .mark : .compare)
        return result.operations.dropLast().enumerated().allSatisfy { index, op in
            op == (index.isMultiple(of: 2) ? .sample : expected)
        }
    }
    func awaitPlan() async {
        while phase == .planning, let task = planning { await task.value }
    }
    var canReviewAgain: Bool {
        [.failed, .timedOut].contains(phase) && worker == nil && goal != nil && (steps.isEmpty || completed < steps.count)
    }
    func reviewAgain() {
        guard canReviewAgain else { return }
        if let source = feed, completed < 2 { windowMark(source, matched: matched); return }
        planID = UUID()
        approved = nil
        observation = nil
        phase = .planning
        launchPlan()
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
        guard phase == .review, observation != nil, completed < steps.count, id == planID, connected, worker == nil else { return }
        guard sourceValid else { phase = .failed; return }
        if steps[completed] == .mark { board.prepare() }
        approved = id
        phase = .ready
    }
    private let timeoutNS: UInt64
    private var deadline: UInt64?
    private var watchdog: Task<Void, Never>?
    private var worker: Task<Void, Never>? { willSet { objectWillChange.send() } }
    @Published private(set) var connected = true { didSet { channel.setOnline(connected) } }
    var draining: Bool { worker != nil && pending == nil }
    private let channel: SessionChannel

    convenience init(provider: SessionProvider, timeoutMS: Int = 5000, planner: MockProvider = MockProvider()) {
        self.init(transport: InMemoryTransport(provider: provider), timeoutMS: timeoutMS, planner: planner)
    }

    init(transport: SessionTransport, timeoutMS: Int, planner: MockProvider = MockProvider()) {
        self.planner = planner
        self.channel = SessionChannel(transport)
        timeoutNS = UInt64(max(1, min(timeoutMS, 60_000))) * 1_000_000
    }

    deinit {
        planning?.cancel()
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

    func plan(_ goal: Goal, rounds: Int = 1, source: SyntheticFeed? = nil) {
        guard phase != .stopped else { return }
        invalidate()
        planID = UUID()
        approved = nil
        observation = nil
        board.reset()
        matched = false
        feed = source
        bound = nil
        planningMS = nil
        self.goal = nil
        restored = 0
        evidence.removeAll()
        steps.removeAll()
        guard (1...10).contains(rounds), goal != .mark || rounds == 1 else { phase = .failed; return }
        self.goal = goal
        self.rounds = rounds
        phase = .planning
        launchPlan()
    }

    @discardableResult func next() -> Bool {
        guard phase == .ready, approved == planID, connected, let generation = channel.generation, let goal = goal, worker == nil,
              completed < steps.count else { return false }
        guard sourceValid else { phase = .failed; return false }
        // A fresh snapshot may support multiple manual steps until the next update.
        if let flow = readings, flow.waiting != nil, flow.take() == nil {
            phase = .failed
            return false
        }
        dispatched = latest
        let turn = Turn(id: UUID(), goal: goal, index: completed, step: steps[completed], changes: bound?.changes)
        pending = turn
        phase = .pending
        deadline = DispatchTime.now().uptimeNanoseconds + timeoutNS
        watchdog = Task { @MainActor [weak self, timeoutNS] in
            do { try await Task.sleep(nanoseconds: timeoutNS) } catch { return }
            _ = self?.expired(turn)
        }
        worker = Task { @MainActor [weak self, channel] in
            do {
                try Task.checkCancellation()
                guard self?.expired(turn) == false else {
                    self?.finish(turn, error: CancellationError())
                    return
                }
                let receipt = try await channel.exchange(turn, generation: generation)
                self?.finish(turn, receipt: receipt)
            } catch {
                self?.finish(turn, error: error)
            }
        }
        return true
    }

    private func finish(_ turn: Turn, receipt: Receipt? = nil, error: Error? = nil) {
        worker = nil
        if phase == .stopped, let start = stopTime {
            drainMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        }
        guard !expired(turn), !Task.isCancelled else { return }
        watchdog?.cancel()
        watchdog = nil
        deadline = nil
        pending = nil
        if let error = error, case SessionFailure.offline = error {
            endReadings()
            connected = false
            phase = .disconnected
            return
        }
        defer { dispatched = nil }
        guard sourceValid, let receipt = receipt, receipt.turn == turn, receipt.verified,
              receipt.outcome == .expected(turn) else {
            phase = .failed
            return
        }
        // Only a verified, live turn can reach the synchronous mock transaction.
        if let flow = readings, let active = flow.active, !flow.finish(active) {
            phase = .failed
            return
        }
        if turn.step == .mark {
            guard approved == planID, turn.goal == .mark, turn.index == 1, completed == 1,
                  board.commitCenter() else { phase = .failed; return }
        }
        evidence.append(receipt)
        if turn.goal == .mark && turn.step == .sample { board.prepare() }
        phase = completed == steps.count ? .complete : .ready
        if phase == .complete { endReadings() }
    }

    private func invalidate() {
        endReadings()
        planning?.cancel()
        watchdog?.cancel()
        watchdog = nil
        deadline = nil
        pending = nil
        worker?.cancel()
    }
    func pause() {
        guard phase == .pending || phase == .ready else { return }
        invalidate()
        if isWindowTask && completed < 2 { approved = nil }
        phase = .paused
    }
    func connectivity(_ online: Bool) {
        connected = online
        if !online && phase == .planning {
            invalidate()
            phase = .disconnected
        }
        if !online && [.review, .ready, .pending, .paused].contains(phase) {
            invalidate()
            phase = .disconnected
        }
        if online && phase == .disconnected {
            planID = UUID()
            approved = nil
            phase = observation == nil || (isWindowTask && completed < 2) ? .failed : .review
        }
    }
    func resume() {
        guard connected, phase == .paused, worker == nil else { return }
        if let source = feed, completed < 2 { windowMark(source, matched: matched); return }
        guard approved == planID else { return }
        phase = .ready
    }
    func stop() {
        guard phase != .stopped else { return }
        stopTime = DispatchTime.now().uptimeNanoseconds
        stateMS = nil
        drainMS = worker == nil ? 0 : nil
        invalidate()
        approved = nil
        phase = .stopped
    }
    func clear() {
        invalidate()
        planID = UUID()
        approved = nil
        observation = nil
        board.reset()
        feed = nil
        bound = nil
        planningMS = nil
        stopTime = nil
        stateMS = nil
        drainMS = nil
        goal = nil
        steps.removeAll()
        restored = 0
        evidence.removeAll()
        phase = .idle
    }
}
