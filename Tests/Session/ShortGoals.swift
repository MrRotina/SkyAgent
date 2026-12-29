import Foundation

@main @MainActor enum ShortGoals {
    static func main() async throws {
        let ui = Console(Session(provider: OfflineProvider()))
        for bad in ["visual click green", "visual click red extra", "visual scroll blue 0",
                    "visual scroll blue 9", "visual scroll red 01", "visual click red\nnext"] {
            precondition(ui.handle(bad) == "invalid visual request")
        }
        for (goal, point, count) in [("visual click red", "79, 79", 1),
                                     ("visual scroll blue 3", "239, 79", 2)] {
            let console = Console(Session(provider: OfflineProvider()))
            let board = console.board
            precondition(console.handle(goal).contains(point))
            for index in 1...count {
                let id = board.token!
                precondition(!board.advance(id))
                _ = console.handle("confirm " + id.uuidString)
                _ = console.handle("next " + id.uuidString)
                while board.draining { await Task.yield() }
                board.poll()
                precondition(board.verified.count == index && !board.confirm(id) && board.released)
                if index < count { try await Task.sleep(nanoseconds: 520_000_000) }
            }
            precondition(board.phase == .complete && board.token == nil)
            print("PASS", goal, point, board.verified)
        }
        let board = ui.board
        func stage(_ source: UUID, age: Double = 0, wrong: Bool = false) -> Bool {
            let frame = VisualFixture(source: source, time: ProcessInfo.processInfo.systemUptime - age)
            return VisualAdapter.shortGoal("visual click red", frame: frame, board: board,
                                           current: { wrong ? nil : frame.id })
        }
        precondition(!stage(UUID()) && !stage(board.boardID, age: 11) && !stage(board.boardID, wrong: true))
        precondition(stage(board.boardID))
        let id = board.token!
        precondition(board.confirm(id))
        _ = ui.handle("stop")
        precondition(board.phase == .stopped && board.verified.isEmpty && board.released && !board.advance(id))
        print("PASS syntax, source, frame, expiry, stop and replay")
    }
}
