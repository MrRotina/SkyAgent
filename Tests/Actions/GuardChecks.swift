import AppKit
import SwiftUI

@MainActor final class FakeBoard: BoardPort {
    var requiresAllowance = false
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
    static func geometry() {
        let board = FakeBoard()
        let initial = board.surface
        let revision = UUID()
        let pixels = CGSize(width: 640, height: 320)
        func snapshot(_ s: Surface, _ size: CGSize) -> ProbeMapping {
            ProbeMapping(surface: s, pixels: size, revision: revision)
        }
        let old = snapshot(initial, pixels)
        precondition(old.map(x: 0, y: 0, current: old) == CGPoint(x: -399.75, y: 219.75))
        precondition(old.map(x: 639, y: 319, current: old) == CGPoint(x: -80.25, y: 60.25))
        for (x, y) in [(-1,0), (0,-1), (640,0), (0,320)] {
            precondition(old.map(x: x, y: y, current: old) == nil)
        }
        for fault in 0...5 {
            var s = initial
            switch fault {
            case 0: s.frame.origin.x += 1
            case 1: s.frame.size.width *= 1.5
            case 2: s.focused = false
            case 3: s.identity.window += 1
            case 4: s.trusted = false
            default: s.identity.instance = UUID()
            }
            precondition(old.map(x: 0, y: 0, current: snapshot(s, pixels)) == nil)
        }
        let restored = ProbeMapping(surface: initial, pixels: pixels, revision: UUID())
        precondition(old.map(x: 0, y: 0, current: restored) == nil)
        precondition(old.map(x: 0, y: 0, current: snapshot(initial, initial.frame.size)) == nil)
        var resized = initial
        resized.frame.size = CGSize(width: 480, height: 240)
        let fresh = ProbeMapping(surface: resized, pixels: pixels, revision: UUID())
        precondition(fresh.map(x: 0, y: 0, current: fresh) == CGPoint(x: -399.625, y: 299.625))
        precondition(board.starts == 0 && board.commits == 0)
        print("PASS probe pixel centers, scaled content, move, resize, focus, revision and edges")
    }
    static func main() async throws {
        geometry()
        let isolated = FakeBoard()
        let pinned = isolated.surface.identity
        let guardOnly = GuardedExecutor(pinned: pinned, port: isolated)
        for action in [Action.scroll(x: 0, y: 0, lines: 1), .typeText("sample"),
                       .chord(.shiftLeft, milliseconds: 20)] {
            do { _ = try isolated.surface.point(action, pinned: pinned); fatalError() }
            catch Block.forbidden {}
            let observation = Observation(target: guardOnly.target, revision: 0,
                                          time: ProcessInfo.processInfo.systemUptime)
            do { try guardOnly.arm(Plan(observation: observation, action: action)); fatalError() }
            catch Block.confirmation {}
        }
        precondition(isolated.starts == 0 && isolated.commits == 0 && guardOnly.state == .idle)
        print("PASS mock-only actions rejected before native board start")
        _ = NSApplication.shared
        for fault in 0...9 {
            var now = 0.0
            let allowance = DesktopAllowance()
            let trial = DesktopTrial(allowance: allowance, clock: { now })
            let port = FakeBoard()
            port.surface.identity = BindingID(scope: .desktop, bundle: "com.skyagent.local",
                pid: ProcessInfo.processInfo.processIdentifier, window: 3, instance: UUID())
            port.requiresAllowance = fault != 9
            if fault == 1 { port.surface.identity.pid += 1 }
            if fault == 2 { port.surface.trusted = false }
            if fault == 3 { now = 31 }
            if fault == 4 { port.surface.identity.bundle = "com.skyagent.actionprobe" }
            if (1...4).contains(fault) {
                do { try trial.prepare(port, native: true); fatalError("unexpected arm") } catch {}
                precondition(allowance.available && port.starts == 0)
                continue
            }
            precondition((try? port.surface.point(.point(x: 159, y: 80), pinned: port.surface.identity)) == nil)
            do { _ = try port.surface.point(.hold(.space, milliseconds: 50), pinned: port.surface.identity)
                fatalError("desktop hold") } catch {}
            try trial.prepare(port, native: fault != 9)
            precondition(allowance.available == (fault == 9))
            if fault != 9 {
                do { try DesktopTrial(allowance: allowance).prepare(port, native: true)
                    fatalError("reused quota") } catch {}
            }
            if fault == 5 { port.covered = true }
            if fault == 6 { trial.poll(focused: false) }
            if fault == 7 { now = 31 }
            if fault == 8 { trial.stop() }
            trial.confirm()
            try await wait(trial.session!.lab)
            trial.confirm()
            precondition(port.commits == (fault == 0 || fault == 9 ? 1 : 0))
        }
        print("PASS desktop scope, budget, timeout, occlusion, cancellation, focus, dry run and replay")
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
        for fault in 0...9 {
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
            case 9: port.surface.geometryID = UUID()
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
        let stale = FakeBoard()
        let gate = GuardedExecutor(pinned: stale.surface.identity, port: stale)
        let old = Plan(observation: Observation(target: gate.target, revision: stale.state.revision,
            time: ProcessInfo.processInfo.systemUptime - 9.5), action: point)
        try gate.arm(old)
        try gate.authorize(old)
        try await Task.sleep(nanoseconds: 550_000_000)
        do { try gate.start(point); fatalError("expired coordinates") } catch Block.stale {}
        gate.releaseAll()
        precondition(stale.starts == 0 && gate.state == .idle)
        print("PASS expired after arming and before dispatch")
        for fault in 0...5 {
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
            case 5: port.surface.geometryID = UUID()
            default: break
            }
            try await wait(lab)
            precondition(port.starts == 1 && port.commits == 0 && port.releases == 1)
            precondition(port.state.held == nil && lab.audit.last?.failure != nil)
        }
        print("PASS permission refusal, hold focus loss, emergency, revocation, partial failure and cancellation")
    }
}
