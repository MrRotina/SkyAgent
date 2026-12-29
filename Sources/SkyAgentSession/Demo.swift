import Foundation

@MainActor public enum SessionDemo {
    public static func run() async {
        let session = Session(provider: OfflineProvider())
        if CommandLine.arguments.dropFirst().first == "--interactive" {
            let console = Console(session)
            print("Offline only: inspect compare mark long review confirm next status history pause resume disconnect connect stop clear quit")
            print("Memory only: visual red 2 A | board | board reverse | confirm <token> | next <token> | status | stop | clear")
            while true {
                print("> ", terminator: "")
                fflush(stdout)
                let line = await Task.detached { readLine() }.value
                guard let command = line, command != "quit" else { break }
                let output = console.handle(command)
                if session.phase == .planning {
                    await session.awaitPlan()
                    print(console.state, session.modelStatus)
                } else { print(output) }
            }
            console.board.stop()
            session.clear()
            print(console.state)
            return
        }
        session.plan(.inspect)
        await session.awaitPlan()
        session.confirm(session.planID)
        while session.next() {
            while session.phase == .pending { try? await Task.sleep(nanoseconds: 1_000_000) }
            if let receipt = session.evidence.last {
                print("offline", receipt.turn.index + 1, receipt.turn.step.rawValue, receipt.verified)
            }
        }
        print(session.phase.rawValue)
        session.clear()
        print("cleared", session.evidence.count)
    }
}
