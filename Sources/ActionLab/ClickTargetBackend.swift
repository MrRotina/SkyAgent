import Foundation

/// Adapter boundary for the isolated ClickTarget test binary only. Snapshots must
/// come from a trusted host and its controller, never from OCR or a model reply.
@MainActor final class ClickTargetSession {
    enum Route { case memory, system }
    enum State { case idle, review, pending, simulated, verifiedNative, blocked, stopped }

    struct Snapshot: Equatable {
        let pid: Int32
        let window: Int
        let generation: UUID
        let capturedAt: Date
        let rect: CGRect
        let marker: CGPoint // AppKit screen coordinates, red centroid
        let controllerBundle: String
        let verifiedTarget: String
        let pinnedPair, parentAlive, active, foreground, ownsPoint: Bool
        let axAllowed, postAllowed, singleRetinaDisplay: Bool

        func eligible(at now: Date) -> Bool {
            pid > 1 && window > 0 && controllerBundle == "com.skyagent.presscontroller" &&
            verifiedTarget == "ClickTarget" && pinnedPair && parentAlive && active &&
            foreground && ownsPoint && axAllowed && postAllowed && singleRetinaDisplay &&
            (0...1).contains(now.timeIntervalSince(capturedAt)) &&
            rect.size == CGSize(width: 640, height: 360) &&
            rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite &&
            marker.x.isFinite && marker.y.isFinite && rect.insetBy(dx: 12, dy: 12).contains(marker)
        }

        /// Reduce to the memory board only. Never reconstruct host coordinates from this grid.
        var step: BoardTask.ReviewedStep {
            .click(Int((marker.x - rect.minX) / 2), Int((rect.maxY - marker.y) * 160 / 360))
        }
    }

    struct Request: Equatable {
        let target: Snapshot
        let approval: UUID
        let board: UUID
        let action: BoardTask.ReviewedStep
    }

    struct Feedback {
        let request: Request
        let receipt: BoardTask.Receipt?
    }

    private let board = BoardTask()
    private let route: Route
    private let sample: @MainActor () -> Snapshot?
    private let backend: ClickTargetBackend
    private var pending: Request?
    private(set) var state = State.idle
    private(set) var feedback: Feedback?
    var preview: Request? { state == .review ? pending : nil }

    init(route: Route = .memory, backend: ClickTargetBackend? = nil,
         sample: @escaping @MainActor () -> Snapshot?) {
        self.route = route
        self.backend = backend ?? MemoryClickTargetBackend()
        self.sample = sample
    }

    private var supported: Bool {
        if route == .system {
            return ClickTargetPolicy.nativeEnabled && (backend as? ClickTargetChannel)?.native == true
        }
        return (backend as? ClickTargetChannel)?.native != true
    }

    private func live(_ target: Snapshot) -> Bool {
        guard supported, state == .review || state == .pending,
              !Task.isCancelled, let current = sample(), current == target,
              current.eligible(at: Date()) else { return false }
        return state == .review || state == .pending
    }

    /// Pin before review. Never retrofit a workspace approval or a multi-action plan.
    func stage(_ steps: [BoardTask.ReviewedStep], observed: Snapshot) {
        guard state == .idle else { return }
        guard supported, observed.eligible(at: Date()), steps == [observed.step], observed.step.allowed(by: ReviewedTool.isolatedFixture),
              case let .click(x,y) = observed.step else { block(); return }
        state = .review
        guard live(observed), board.proposeMarker(board: board.boardID, x: x, y: y, scroll: nil,
              current: { [weak self] in self?.live(observed) == true }),
              let id = board.token else { block(); return }
        pending = Request(target: observed, approval: id, board: board.boardID, action: observed.step)
    }

    func confirm(_ request: Request) async {
        guard state == .review else { return }
        guard pending == request, live(request.target),
              board.matches(request.action, approval: request.approval, revision: 0)
        else { block(); return }
        pending = nil
        state = .pending
        guard live(request.target), let reply = await backend.submit(request, board: board),
              state == .pending, reply.request == request, board.released
        else { block(); return }
        if route == .system {
            guard supported, let channel = backend as? ClickTargetChannel, channel.verifiedNative,
                  channel.live(), reply.receipt == nil, board.lastReceipt == nil else { block(); return }
            feedback = reply
            state = .verifiedNative
            return
        }
        guard live(request.target), let receipt = reply.receipt,
              receipt == board.lastReceipt, receipt.approval == request.approval,
              receipt.board == request.board, receipt.step == .click,
              receipt.revision == 1, board.phase == .complete else { block(); return }
        feedback = reply
        state = .simulated
    }

    private func block() {
        if state != .stopped { state = .blocked }
        pending = nil
        board.stop()
        backend.cancel()
    }

    func stop() {
        state = .stopped
        block()
    }
}

/// Simulated and signed receipts are deliberately non-interchangeable.
@MainActor protocol ClickTargetBackend: AnyObject {
    func submit(_ request: ClickTargetSession.Request, board: BoardTask) async -> ClickTargetSession.Feedback?
    func cancel()
}

@MainActor final class MemoryClickTargetBackend: ClickTargetBackend {
    private var used = false
    private var cancelled = false
    func cancel() { cancelled = true }

    func submit(_ request: ClickTargetSession.Request, board: BoardTask) async -> ClickTargetSession.Feedback? {
        guard !used, !cancelled, !Task.isCancelled, request.board == board.boardID else { return nil }
        used = true
        let target = request.target
        guard let number = UInt32(exactly: target.window),
              let dispatch = ReviewedDispatch(board, approval: request.approval, step: request.action,
                observation: .init(scope: .clickTarget(pid: target.pid, window: number),
                    generation: target.generation, sequence: 1, timestamp: target.capturedAt),
                revision: 0, fresh: { [weak self] in self?.cancelled == false && target.eligible(at: Date()) }),
              dispatch.submitMemory() else { return nil }
        while dispatch.outcome == .awaitingReceipt {
            dispatch.pollMemory()
            if dispatch.outcome == .awaitingReceipt { await Task.yield() }
        }
        // A simulation has no native visual effect. Never promote this to native success.
        guard !cancelled, !Task.isCancelled, dispatch.outcome == .awaitingObservation,
              let receipt = board.lastReceipt else { return nil }
        return .init(request: request, receipt: receipt)
    }
}
