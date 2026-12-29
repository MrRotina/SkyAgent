import AppKit
import SwiftUI

@MainActor final class FakeBoard: BoardPort {
    var state = Board()
    var surface = Surface(identity: BindingID(bundle: "com.skyagent.actionprobe", pid: 123, window: 7,
        instance: UUID()), frame: CGRect(x: -400, y: 60, width: 320, height: 160), focused: true, trusted: true)
    var covered = false
    var failDown = false
    var starts = 0, commits = 0, releases = 0
    var last: CGPoint?
    func snapshot() throws -> Surface { surface }
    func owns(_ point: CGPoint) -> Bool { !covered }
    func begin(_ action: Action, at point: CGPoint?, expected: Surface) throws {
        starts += 1
        last = point
        if case let .hold(key, _) = action { state.held = key }
        if failDown { throw Block.execution }
    }
    func commit(_ action: Action, at point: CGPoint?, expected: Surface) throws {
        commits += 1
        if case let .point(x,y) = action {
            state.x = x
            state.y = y
            state.marks += 1
        } else { state.taps += 1 }
        state.revision += 1
    }
    func release(_ key: Action.Key) {
        precondition(state.held == key)
        releases += 1
        state.held = nil
    }
}

@main @MainActor enum GuardChecks {
    static func wait(_ lab: Lab) async throws {
        for _ in 0..<100 where lab.running { try await Task.sleep(nanoseconds: 5_000_000) }
        precondition(!lab.running)
    }
    static func main() async throws {
        _ = NSApplication.shared
        for scenario in 0...3 {
            let port = FakeBoard()
            let probe = ProbeSession(identity: port.surface.identity, port: port)
            precondition(probe.ticket == nil && port.starts == 0)
            if scenario == 0 { port.surface.trusted = false }
            do { try probe.arm(hold: scenario == 3) }
            catch Block.permission {
                precondition(scenario == 0 && probe.ticket == nil && port.starts == 0)
                continue
            }
            let ticket = probe.ticket!
            precondition(probe.gate.state == .armed && port.starts == 0)
            probe.confirm(scenario == 1 ? UUID() : ticket)
            if scenario == 3 {
                for _ in 0..<100 where port.starts == 0 { try await Task.sleep(nanoseconds: 1_000_000) }
                probe.stop()
            }
            try await wait(probe.lab)
            precondition(probe.ticket == nil && port.commits == (scenario == 2 ? 1 : 0))
            if scenario == 3 { precondition(port.releases == 1 && probe.lab.stopped) }
            probe.confirm(ticket)
            precondition(port.starts <= 1 && port.state.held == nil)
        }
        print("PASS probe permission, arm without dispatch, confirm, replay and release")
        let point = Action.point(x: 0, y: 159)
        for fault in 0...8 {
            let port = FakeBoard()
            let gate = GuardedExecutor(pinned: port.surface.identity, port: port)
            let status = NSHostingView(rootView: GuardStatus(executor: gate))
            precondition(status.fittingSize.height > 0 && gate.state == .idle)
            let lab = Lab(executor: gate)
            lab.propose(point)
            try gate.arm(lab.plan!)
            precondition(gate.state == .armed)
            switch fault {
            case 0: port.surface.identity.bundle = "other"
            case 1: port.surface.identity.pid += 1
            case 2: port.surface.identity.window += 1
            case 3: port.surface.identity.instance = UUID()
            case 4: port.surface.focused = false
            case 5: port.surface.trusted = false
            case 6: port.surface.frame.origin.x += 1
            case 7: port.covered = true
            default: break
            }
            lab.execute()
            lab.execute()
            try await wait(lab)
            precondition(gate.state == .idle)
            if fault == 8 {
                precondition(port.starts == 1 && port.commits == 1 && lab.audit.last?.failure == nil)
                precondition(port.last == CGPoint(x: -399.5, y: 60.5))
            } else { precondition(port.starts == 0 && lab.audit.last?.failure != nil) }
        }
        print("PASS idle/armed, identity, focus, trust, movement, occlusion, conversion and duplicate refusal")
        let invalid = FakeBoard()
        invalid.surface.trusted = false
        let locked = GuardedExecutor(pinned: invalid.surface.identity, port: invalid)
        let denied = Lab(executor: locked)
        denied.propose(point)
        do { try locked.arm(denied.plan!); fatalError() } catch Block.permission {}
        denied.execute()
        try await wait(denied)
        precondition(invalid.starts == 0)
        for fault in 0...4 {
            let port = FakeBoard()
            let gate = GuardedExecutor(pinned: port.surface.identity, port: port)
            let lab = Lab(executor: gate)
            lab.propose(.hold(.space, milliseconds: 1500))
            try gate.arm(lab.plan!)
            port.failDown = fault == 3
            lab.execute()
            for _ in 0..<100 where port.starts == 0 { try await Task.sleep(nanoseconds: 1_000_000) }
            switch fault {
            case 0: port.surface.focused = false
            case 1: lab.cancel(emergency: true)
            case 2: port.surface.trusted = false
            case 4: lab.cancel(emergency: false)
            default: break
            }
            try await wait(lab)
            precondition(port.starts == 1 && port.commits == 0 && port.releases == 1)
            precondition(port.state.held == nil && lab.audit.last?.failure != nil)
        }
        print("PASS permission refusal, hold focus loss, emergency, revocation, partial failure and cancellation")
    }
}
