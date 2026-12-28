import AppKit
import SwiftUI

@MainActor final class Fault: ActionExecutor {
    enum Mode { case throwOnStart, noChange, changeTarget, stuck }
    let mode: Mode
    let base = MockExecutor()
    var target: Target
    var board: Board { base.board }
    init(_ mode: Mode) {
        self.mode = mode
        target = base.target
    }
    func start(_ action: Action) throws {
        try base.start(action)
        if mode == .throwOnStart { throw Block.execution }
        if mode == .changeTarget {
            target = Target(application: "SkyAgentActionLab", window: UUID(), width: 320, height: 160)
        }
    }
    func finish(_ action: Action) throws {
        if mode != .noChange { try base.finish(action) }
    }
    func releaseAll() { if mode != .stuck { base.releaseAll() } }
}

@main @MainActor enum Checks {
    static func settle(_ lab: Lab) async throws {
        for _ in 0..<100 {
            if !lab.running { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        fatalError("did not stop")
    }
    static func main() async throws {
        _ = NSApplication.shared
        var now = 100.0
        let executor = MockExecutor()
        let lab = Lab(executor: executor, clock: { now })
        let view = NSHostingView(rootView: ActionPanel(lab: lab))
        precondition(view.fittingSize.width == 570)
        let target = executor.target
        let validator = ActionValidator(allowed: target)
        let obs = Observation(target: target, revision: 0, time: now)
        func reject(_ reason: Block, _ action: Action, other: Target? = nil, revision: UInt64 = 0, time: Double = 100) {
            let current = Observation(target: other ?? target, revision: revision, time: now)
            let plan = Plan(observation: Observation(target: target, revision: 0, time: time), action: action)
            do {
                try validator.check(plan, current: current, now: now, lastStart: nil, consent: UUID())
                fatalError("accepted invalid plan")
            } catch { precondition((error as? Block) == reason) }
        }
        let point = Action.point(x: 319, y: 159)
        reject(.target, point, other: Target(application: "other", window: target.window, width: 320, height: 160))
        reject(.target, point, other: MockExecutor().target)
        reject(.stale, point, revision: 1)
        reject(.stale, point, time: 89)
        reject(.stale, point, time: 101)
        reject(.bounds, .point(x: -1, y: 0))
        reject(.bounds, .point(x: 0, y: 160))
        reject(.bounds, .point(x: 320, y: 0))
        reject(.duration, .hold(.left, milliseconds: 19))
        reject(.duration, .hold(.right, milliseconds: Int.max))
        reject(.confirmation, .clearBoard)
        try validator.check(Plan(observation: obs, action: point), current: obs, now: now, lastStart: 99.5, consent: nil)
        print("PASS layout, target, stale/future observation, coordinates, duration and rate boundary")
        lab.propose(point)
        lab.execute()
        lab.execute()
        try await settle(lab)
        precondition(lab.board.marks == 1 && lab.board.x == 319 && lab.audit.count == 1)
        lab.propose(point)
        lab.execute()
        precondition(lab.audit.last?.failure == .rate)
        now += 1
        lab.propose(.clearBoard)
        lab.confirm(lab.plan!.id)
        lab.propose(.clearBoard)
        lab.execute()
        precondition(lab.audit.last?.failure == .confirmation && lab.board.marks == 1)
        lab.propose(.clearBoard)
        lab.confirm(lab.plan!.id)
        lab.execute()
        try await settle(lab)
        precondition(lab.board.marks == 0 && lab.consent == nil && lab.plan == nil)
        lab.propose(point)
        now += 11
        lab.execute()
        precondition(lab.audit.last?.failure == .stale)
        print("PASS no double dispatch, one-use confirmation, expiry and verified reset")
        for emergency in [false, true] {
            now += 1
            lab.propose(.hold(.space, milliseconds: 1500))
            lab.execute()
            for _ in 0..<100 where lab.board.held == nil { try await Task.sleep(nanoseconds: 1_000_000) }
            precondition(lab.board.held == .space)
            lab.cancel(emergency: emergency)
            precondition(lab.board.held == nil && lab.stopped == emergency)
            try await settle(lab)
            precondition(lab.audit.last?.failure == .cancelled && lab.board.taps == 0)
            if emergency {
                lab.propose(point)
                precondition(lab.plan == nil)
                lab.reset()
            }
        }
        now += 1
        lab.propose(.hold(.left, milliseconds: 20))
        lab.execute()
        try await settle(lab)
        precondition(lab.board.taps == 1 && lab.board.held == nil)
        for _ in 0..<40 { lab.propose(point); lab.execute() }
        precondition(lab.audit.count == 32 && lab.audit.allSatisfy { $0.failure == .rate })
        print("PASS hold completion, cancellation, emergency latch, release and audit bound")
        for (mode, expected) in [(Fault.Mode.throwOnStart, Block.execution), (.noChange,.verification),
                                 (.changeTarget,.target), (.stuck,.verification)] {
            let test = Lab(executor: Fault(mode))
            test.propose(.hold(.space, milliseconds: 20))
            test.execute()
            try await settle(test)
            precondition(test.audit.last?.failure == expected)
            if mode != .stuck { precondition(test.board.held == nil) }
            if mode == .stuck { test.reset(); precondition(test.stopped) }
        }
        print("PASS partial failure, missing postcondition, target swap and stuck-key lockout")
    }
}
