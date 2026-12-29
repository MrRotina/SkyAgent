import Foundation

/// No text, credentials, model commands or system actions cross this boundary.
enum Goal: String { case inspect, compare }
enum Step: String { case sample, classify, compare, summarize }
struct Turn: Equatable {
    let id: UUID
    let goal: Goal
    let index: Int
    let step: Step
}
struct Receipt: Equatable {
    let turn: Turn
    let verified: Bool
}
enum SessionFailure: Error { case offline, invalid }
@MainActor protocol SessionProvider {
    func evaluate(_ turn: Turn) async throws -> Receipt
}
struct OfflineProvider: SessionProvider {
    func evaluate(_ turn: Turn) async throws -> Receipt {
        try await Task.sleep(nanoseconds: 50_000_000)
        return Receipt(turn: turn, verified: true)
    }
}

@MainActor final class Session {
    enum Phase: String { case idle, ready, pending, paused, disconnected, timedOut, failed, complete, stopped }
    private(set) var phase = Phase.idle
    private(set) var goal: Goal?
    private(set) var evidence: [Receipt] = []
    private(set) var pending: Turn?
    private var steps: [Step] = []
    private let timeoutNS: UInt64
    private var deadline: UInt64?
    private var watchdog: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var connected = true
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
        self.goal = nil
        evidence.removeAll()
        steps.removeAll()
        guard (1...10).contains(rounds) else { phase = .failed; return }
        self.goal = goal
        let middle: Step = goal == .inspect ? .classify : .compare
        for _ in 0..<rounds { steps += [.sample, middle] }
        steps.append(.summarize)
        phase = connected ? .ready : .disconnected
    }

    @discardableResult func next() -> Bool {
        guard phase == .ready, connected, let goal = goal, worker == nil,
              evidence.count < steps.count else { return false }
        let turn = Turn(id: UUID(), goal: goal, index: evidence.count, step: steps[evidence.count])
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
        guard let receipt = receipt, receipt.turn == turn, receipt.verified else {
            phase = .failed
            return
        }
        evidence.append(receipt)
        phase = evidence.count == steps.count ? .complete : .ready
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
        if !online && [.ready, .pending, .paused].contains(phase) {
            invalidate()
            phase = .disconnected
        }
        if online && phase == .disconnected { phase = .paused }
    }
    func resume() {
        guard connected, phase == .paused, worker == nil else { return }
        phase = .ready
    }
    func stop() { invalidate(); phase = .stopped }
    func clear() {
        invalidate()
        goal = nil
        steps.removeAll()
        evidence.removeAll()
        phase = .idle
    }
}
