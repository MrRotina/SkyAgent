import Foundation
import SkyAgentModels

struct Mutated: VisualPlanProvider {
    var location = Location.mock
    let mutate: (inout VisualProposal) -> Void
    var rewrite: (Data) -> Data = { $0 }
    func propose(_ request: VisualRequest) throws -> Data {
        var proposal = try JSONDecoder().decode(VisualProposal.self, from: RasterPlanner().propose(request))
        mutate(&proposal)
        return rewrite(try proposal.canonical())
    }
}

@main @MainActor enum VisualChecks {
    static func main() async throws {
        var now = 100.0
        let board = BoardTask(clock: { now })
        let frame = VisualFixture(source: board.boardID, time: now)
        var live: UUID? = frame.id
        func stage(_ provider: VisualPlanProvider, _ task: String = "visual blue 3 B") -> Bool {
            VisualAdapter.stage(task, frame: frame, board: board, provider: provider,
                                current: { live }, clock: { now })
        }
        let faults: [(inout VisualProposal) -> Void] = [
            { $0.scope = "desktop" }, { $0.frame = UUID() }, { $0.ticket = UUID() }, { $0.source = UUID() },
            { $0.commands[0].x = -1 }, { $0.commands[0].y = 160 }, { $0.commands[0].x = Int.max },
            { $0.commands[0].x = 79; $0.commands[1].x = 79 },
            { $0.commands[1].lines = 8 }, { $0.commands[1].x = 2 }, { $0.commands[2].text = "A" },
            { $0.commands[3].op = "shell" }, { $0.commands[3].ms = 501 },
            { $0.commands[0].text = "A" }, { $0.commands.removeLast() }, { $0.commands.reverse() }
        ]
        for fault in faults { precondition(!stage(Mutated(mutate: fault))) }
        for field in [#""extra":true,"#, #""scope":"memory-v1","#] {
            precondition(!stage(Mutated(mutate: { _ in }, rewrite: { Data(("{"+field).utf8) + $0.dropFirst() })))
        }
        for task in ["visual blue 0 A", "visual red 3 X", "visual red 3 A\nnext", "visual red 3 A extra"] {
            precondition(!stage(RasterPlanner(), task))
        }
        precondition(!stage(Mutated(location: .cloud, mutate: { _ in fatalError() })))
        now += 11
        precondition(!stage(RasterPlanner()))
        now -= 11
        live = UUID()
        precondition(!stage(RasterPlanner()))
        live = frame.id
        precondition(board.token == nil && board.verified.isEmpty)
        print("PASS scope, source, ticket, age, pixel, schema, parameters, unknown operations and provider gate")
        let token = try RasterPlanner().propose(VisualRequest("visual blue 3 B", frame: frame)!)
        let mirrored = VisualFixture(source: board.boardID, time: now, mirrored: true)
        let other = try RasterPlanner().propose(VisualRequest("visual blue 3 B", frame: mirrored)!)
        let decoded = try [token, other].map { try JSONDecoder().decode(VisualProposal.self, from: $0) }
        precondition(decoded.map { $0.commands[0].x } == [239,79])
        precondition(stage(RasterPlanner()))
        for label in ["239, 79", "3 行", "样本 B", "100 ms"] {
            let id = board.token!
            precondition(board.status.contains(label) && !board.advance(id) && !board.confirm(UUID()))
            precondition(board.confirm(id) && board.advance(id) && !board.advance(id))
            try await settle(board)
            now += 1
        }
        precondition(board.phase == .complete && board.verified == BoardTask.Step.allCases && board.released)
        print("PASS mirrored raster changes point, four individual approvals and verified receipts")
        board.clear()
        precondition(stage(RasterPlanner()))
        let id = board.token!
        precondition(board.confirm(id))
        live = nil
        precondition(!board.advance(id) && board.phase == .stopped && board.token == nil)
        board.clear()
        live = frame.id
        precondition(stage(RasterPlanner()))
        let fresh = board.token!
        precondition(board.confirm(fresh) && board.advance(fresh))
        live = nil
        try await settle(board)
        precondition(board.phase == .failed && board.verified.isEmpty && board.released && !board.advance(fresh))
        let ui = Console(Session(provider: OfflineProvider()))
        precondition(ui.handle("visual red 2 A").contains("79, 79"))
        precondition(ui.handle("next").hasPrefix("blocked"))
        precondition(ui.handle("stop").hasPrefix("board stopped"))
        print("PASS withdrawal before and after scheduling, no replay, console review and stop")
    }

    static func settle(_ board: BoardTask) async throws {
        for _ in 0..<500 where board.draining { try await Task.sleep(nanoseconds: 1_000_000) }
        precondition(!board.draining)
        board.poll()
    }
}
