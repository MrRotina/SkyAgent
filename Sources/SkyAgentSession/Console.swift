import Foundation

/// Typed operator controls only. Provider replies cannot feed this parser.
@MainActor final class Console {
    let session: Session
    init(_ session: Session) { self.session = session }
    func handle(_ text: String) -> String {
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
