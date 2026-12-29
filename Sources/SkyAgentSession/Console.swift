#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation

/// Typed operator controls only. Provider replies cannot feed this parser.
@MainActor final class Console {
    let session: Session
    let board: BoardTask
    private var visualFrame: UUID?
    init(_ session: Session, board: BoardTask? = nil) {
        self.session = session
        self.board = board ?? BoardTask()
    }
    func handle(_ text: String) -> String {
        board.poll()
        if text.hasPrefix("visual ") {
            guard session.phase == .idle, session.connected, !session.draining,
                  board.phase == .idle else { return "blocked " + state }
            let frame = VisualFixture(source: board.boardID, time: ProcessInfo.processInfo.systemUptime)
            visualFrame = frame.id
            let current = { [weak self] in self?.visualFrame }
            guard VisualAdapter.shortGoal(text, frame: frame, board: board, current: current) ||
                  VisualAdapter.stage(text, frame: frame, board: board, provider: RasterPlanner(),
                                      current: current) else {
                visualFrame = nil
                return "invalid visual request"
            }
            return board.status
        }
        if text == "board" || text == "board reverse" {
            guard session.phase == .idle, session.connected, !session.draining else { return "blocked " + state }
            let order = BoardTask.Step.allCases
            guard board.replace(text == "board" ? order : Array(order.reversed())) else {
                return "blocked " + board.status
            }
            return board.status
        }
        if board.phase != .idle {
            switch text {
            case "status", "history": break
            case "stop", "pause": board.stop()
            case "disconnect":
                board.stop()
                session.connectivity(false)
            case "clear": visualFrame = nil; board.clear()
            default:
                guard session.connected, let token = board.token else { return "blocked " + board.status }
                if text == "confirm " + token.uuidString && board.confirm(token) { break }
                if text == "next " + token.uuidString && board.advance(token) { break }
                return "blocked " + board.status
            }
            return board.status
        }
        switch text {
        case "review": session.reviewAgain()
        case "inspect": session.plan(.inspect)
        case "compare": session.plan(.compare)
        case "long": session.plan(.compare, rounds: 10)
        case "confirm": session.confirm(session.planID)
        case "next": guard session.next() else { return "blocked " + state }
        case "pause": session.pause()
        case "disconnect": session.connectivity(false)
        case "connect": session.connectivity(true)
        case "resume": session.resume()
        case "stop": session.stop()
        case "clear": session.clear()
        case "status": break
        case "history":
            return session.evidence.map { "\($0.turn.index + 1) \($0.turn.step.rawValue) verified \($0.outcome.label)" }
                .joined(separator: "\n") + "\n" + (session.feedback.map { $0 + "\n" } ?? "") + state
        default: if !session.submit(text) { return "unknown command" }
        }
        return state
    }
    var state: String {
        let goal = session.goal?.rawValue ?? "-"
        let step = session.pending?.step.rawValue ?? "-"
        let wait = session.draining ? " draining" : ""
        return "\(session.phase.rawValue) goal=\(goal) pending=\(step) verified=\(session.evidence.count)\(wait)"
    }
}
