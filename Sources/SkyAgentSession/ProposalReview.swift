#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Combine
import Foundation

/// One validated synthetic proposal. A view refreshes on observation changes
/// and while draining. The executor checks the same live binding independently.
@MainActor public final class ProposalReview: ObservableObject {
    public let source, frame, ticket: UUID
    public let captured: TimeInterval
    @Published public private(set) var phase = BoardTask.Phase.review
    @Published public private(set) var status = ""
    @Published public private(set) var token: UUID?
    @Published public private(set) var receipts = [BoardTask.Step]()
    private let board: BoardTask
    private let valid: () -> Bool
    public var released: Bool { board.released }
    public var draining: Bool { board.draining }

    init?(_ data: Data, request: VisualRequest, board: BoardTask,
          current: @escaping () -> (UUID, UUID)?,
          clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        let frozen = request.frame
        source = frozen.source
        frame = frozen.id
        captured = frozen.time
        ticket = request.ticket
        self.board = board
        let match = { () -> UUID? in
            guard let (s, f) = current(), s == frozen.source, f == frozen.id else { return nil }
            return f
        }
        valid = { match() != nil && (0...10).contains(clock() - frozen.time) }
        guard VisualAdapter.review(data, request: request, board: board, current: match, clock: clock)
        else { return nil }
        sync()
    }

    init?(goal: String, frame image: VisualFixture, board: BoardTask,
          clock: @escaping () -> TimeInterval, attached: @escaping () -> Bool, preview: (Int, Int, Int?) -> Void) {
        source = image.source
        frame = image.id
        captured = image.time
        ticket = UUID()
        self.board = board
        valid = { attached() && (0...10).contains(clock() - image.time) }
        guard VisualAdapter.shortGoal(goal, frame: image, board: board, clock: clock,
                                      preview: preview, current: { attached() ? image.id : nil }) else { return nil }
        sync()
    }

    private func sync() {
        receipts = board.verified
        token = [.review, .ready].contains(board.phase) ? board.token : nil
        status = board.status
        phase = board.phase
    }

    public func refresh() {
        guard [.review, .ready, .pending].contains(phase) else { return }
        guard valid(), phase == board.phase, phase == .pending || token == board.token
        else { stop(); return }
        board.poll()
        sync()
    }

    public func confirm(_ id: UUID) -> Bool {
        refresh()
        guard phase == .review, token == id else { return false }
        defer { sync() }
        return board.confirm(id)
    }

    public func advance(_ id: UUID) -> Bool {
        refresh()
        guard phase == .ready, token == id else { return false }
        defer { sync() }
        return board.advance(id)
    }

    public func stop() {
        guard [.review, .ready, .pending].contains(phase) else { return }
        board.stop()
        sync()
    }
}
