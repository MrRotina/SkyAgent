import Foundation

@MainActor final class Fake: PressPort, StopKey {
    var trusted = true, focused = true, clear = true, conflict = false, partial = false
    var count = 0, calls = 0, removals = 0
    var id = Destination(pid: 999999, launch: Date(), window: UUID(), bundle: "com.skyagent.pressfixture")
    var interrupt = false
    var callback: (() -> Void)?
    func read() throws -> Reading {
        Reading(destination: id, focused: focused, unobscured: clear, count: count)
    }
    func pressOnce(allowed: () -> Bool) throws {
        if interrupt { callback?() }
        guard allowed() else { throw Refusal.stopped }
        calls += 1
        if partial { throw Refusal.unexpected }
    }
    func install(_ stop: @escaping () -> Void) throws {
        if conflict { throw Refusal.denied }
        callback = stop
    }
    func remove() { callback = nil; removals += 1 }
}

@main @MainActor enum Checks {
    static func main() throws {
        let uuid = UUID().uuidString
        let valid = uuid + " 20 -200.5 100"
        precondition(Handshake(valid)?.center.x == -200.5)
        for invalid in ["", "x 20 10 10", uuid + " 0 2 3", uuid + " 1 nan 3",
                        uuid + " 1 3 inf", valid + " extra", valid + "\n" + valid] {
            precondition(Handshake(invalid) == nil)
        }
        precondition(childStart(getpid()) == nil)
        print("PASS bounded handshake parsing and self-target refusal")
        for fault in 0...15 {
            let f = Fake()
            var now = 0.0
            let t = PressTrial(expected: f.id, port: f, key: f, now: { now })
            f.trusted = fault != 1
            f.conflict = fault == 2
            if fault < 3 {
                precondition((try? t.arm(approved: fault != 0)) == nil && f.calls == 0 && f.callback == nil)
                continue
            }
            let ticket = try t.arm(approved: true)
            switch fault {
            case 3: f.callback?()
            case 4: f.trusted = false
            case 5: f.focused = false
            case 6: f.clear = false
            case 7: now = 5
            case 8: f.id = Destination(pid: f.id.pid, launch: f.id.launch, window: UUID(), bundle: f.id.bundle)
            case 9: f.count = 1
            case 11: f.partial = true
            case 15: f.interrupt = true
            default: break
            }
            try? t.confirm(fault == 10 ? UUID() : ticket)
            switch fault {
            case 12: f.callback?()
            case 13: now = 6
            case 14: f.count = 1
            default: break
            }
            t.poll()
            try? t.confirm(ticket)
            precondition(t.phase == (fault == 14 ? .verified : fault >= 11 ? .uncertain : .stopped))
            precondition(f.calls == ((11...14).contains(fault) ? 1 : 0) && f.removals == 1 && f.callback == nil)
        }
        print("PASS 16 isolated press scenarios, fake target and stop key only")
    }
}
