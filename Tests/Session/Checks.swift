import Foundation

@MainActor final class Delayed: SessionProvider {
    var calls = 0
    var blocked: CheckedContinuation<Receipt, Never>?
    var latest: Turn?
    func evaluate(_ turn: Turn) async throws -> Receipt {
        calls += 1
        latest = turn
        return await withCheckedContinuation { blocked = $0 }
    }
    func release() {
        blocked!.resume(returning: Receipt(turn: latest!, verified: true))
        blocked = nil
    }
}

@MainActor struct Fixture: SessionProvider {
    let fault: Int
    func evaluate(_ turn: Turn) async throws -> Receipt {
        if fault == 1 { throw SessionFailure.offline }
        if fault == 2 { throw SessionFailure.invalid }
        let wrong = Turn(id: UUID(), goal: turn.goal, index: turn.index, step: turn.step)
        return Receipt(turn: fault == 3 ? wrong : turn, verified: fault != 4)
    }
}

@main @MainActor enum Checks {
    static func wait(_ ready: () -> Bool) async {
        for _ in 0..<1000 {
            if ready() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        fatalError("test timed out")
    }
    static func main() async throws {
        try await recovery()
        let voice = Session(provider: Fixture(fault: 0))
        voice.plan(.inspect)
        let stale = voice.planID
        voice.simulatedSpeech("确认计划")
        precondition(!voice.next())
        voice.simulatedSpeech("改为比较")
        voice.confirm(stale)
        precondition(voice.phase == .review && !voice.next())
        voice.connectivity(false)
        voice.connectivity(true)
        precondition(voice.phase == .review)
        voice.confirm(voice.planID)
        voice.simulatedSpeech("暂停")
        precondition(voice.phase == .paused && !voice.next())
        voice.resume()
        precondition(voice.next())
        voice.simulatedSpeech("停止")
        await wait { !voice.draining }
        voice.simulatedSpeech("改为比较")
        precondition(voice.phase == .stopped && voice.evidence.isEmpty)
        voice.clear()
        voice.confirm(stale)
        precondition(voice.phase == .idle && !voice.next())
        print("PASS plan-bound confirmation, transcript allowlist, reconnect before approval, stop latch")
        let delayed = Delayed()
        let limited = Session(provider: delayed, timeoutMS: 50)
        let ui = Console(limited)
        precondition(ui.handle("inspect").hasPrefix("review"))
        precondition(!limited.next() && ui.handle("confirm").hasPrefix("ready"))
        precondition(ui.handle("next").hasPrefix("pending"))
        await wait { delayed.blocked != nil }
        await wait { limited.phase == .timedOut }
        precondition(limited.draining && !limited.next())
        precondition(ui.handle("resume").hasPrefix("timedOut"))
        delayed.release()
        await wait { !limited.draining }
        precondition(delayed.calls == 1 && limited.evidence.isEmpty && limited.phase == .timedOut)
        precondition(ui.handle("next") == "blocked " + ui.state)
        precondition(ui.handle("next; inspect") == "unknown command")
        precondition(ui.handle("clear").hasPrefix("idle"))
        print("PASS timeout, late receipt rejection, no automatic retry, strict operator controls")
        var maxNS: UInt64 = 0
        for interruption in 0...4 {
            let p = Delayed()
            let s = Session(provider: p)
            s.plan(.inspect)
            s.confirm(s.planID)
            precondition(s.next() && !s.next())
            await wait { p.blocked != nil }
            let begin = DispatchTime.now().uptimeNanoseconds
            switch interruption {
            case 0: s.pause()
            case 1: s.connectivity(false)
            case 2: s.plan(.compare)
            case 3: s.stop()
            default: s.clear()
            }
            maxNS = max(maxNS, DispatchTime.now().uptimeNanoseconds - begin)
            precondition(s.pending == nil && s.draining && !s.next())
            p.release()
            await wait { !s.draining }
            precondition(s.evidence.isEmpty && p.calls == 1)
            if interruption == 1 {
                s.resume()
                precondition(!s.next())
                s.connectivity(true)
                precondition(s.phase == .paused && !s.next() && p.calls == 1)
            }
            if interruption <= 1 {
                s.resume()
                precondition(s.phase == .ready && p.calls == 1)
            }
            if interruption == 2 { precondition(s.goal == .compare && s.phase == .review) }
            if interruption == 3 { s.plan(.compare); precondition(s.phase == .stopped) }
            s.clear()
            precondition(s.goal == nil && s.evidence.isEmpty && s.phase == .idle)
        }
        print("PASS interruption, disconnect, replacement, stop, clear, late response. Max synchronous invalidation ns", maxNS)
        for fault in 1...4 {
            let s = Session(provider: Fixture(fault: fault))
            s.plan(.inspect)
            s.confirm(s.planID)
            precondition(s.next())
            await wait { s.phase != .pending }
            precondition(s.phase == (fault == 1 ? .disconnected : .failed))
            precondition(!s.next() && s.evidence.isEmpty)
        }
        let s = Session(provider: Fixture(fault: 0))
        s.plan(.compare, rounds: 11)
        precondition(s.phase == .failed && !s.next())
        s.plan(.compare, rounds: 10)
        s.confirm(s.planID)
        for i in 0..<21 {
            precondition(s.next())
            await wait { s.phase != .pending }
            precondition(s.evidence[i].turn.index == i)
            if i == 6 { s.pause(); s.resume() }
        }
        precondition(s.phase == .complete && !s.next() && s.evidence.count == 21)
        s.clear()
        precondition(s.evidence.isEmpty)
        print("PASS provider faults, bounded 21-step history, resume and cleanup")
    }
}

extension Checks {
    static func recovery() async throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = CheckpointStore(directory: temp)
        func reject(_ op: () throws -> Void) {
            do { try op(); fatalError("unexpected success") } catch {}
        }
        let source = Session(provider: Fixture(fault: 0))
        source.plan(.inspect)
        reject { try source.save(to: store) }
        source.confirm(source.planID)
        precondition(source.next())
        await wait { source.phase == .ready }
        try source.save(to: store)
        precondition(source.phase == .paused)
        source.connectivity(false)
        try source.save(to: store)
        let fresh = Session(provider: Fixture(fault: 0))
        let found = try fresh.restore(from: store)
        precondition(found && fresh.phase == .disconnected && fresh.completed == 1 && fresh.evidence.isEmpty)
        fresh.connectivity(true)
        fresh.confirm(source.planID)
        precondition(fresh.phase == .review && !fresh.next())
        fresh.confirm(fresh.planID)
        for index in 1...2 {
            precondition(fresh.next())
            await wait { fresh.phase != .pending }
            precondition(fresh.evidence.last?.turn.index == index)
        }
        precondition(fresh.phase == .complete && fresh.completed == 3)
        reject { _ = try fresh.restore(from: store) }
        fresh.clear()
        let slow = Delayed()
        let active = Session(provider: slow)
        active.plan(.compare, rounds: 10)
        active.confirm(active.planID)
        precondition(active.next())
        await wait { slow.blocked != nil }
        try active.save(to: store)
        slow.release()
        await wait { !active.draining }
        let restored = try fresh.restore(from: store)
        precondition(restored && fresh.completed == 0 && fresh.steps.count == 21 && fresh.phase == .review)
        fresh.clear()
        reject { try store.save(.init(goal: .inspect, rounds: 1, completed: 3, disconnected: false)) }
        let data = try Data(contentsOf: store.file)
        precondition(data.count == 37)
        for bad in [Data(), data.dropLast(), data + Data([0]), Data([2]) + data.dropFirst(), data.dropLast() + Data([data.last! ^ 1])] {
            try bad.write(to: store.file)
            reject { _ = try fresh.restore(from: store) }
            precondition(fresh.phase == .idle && fresh.completed == 0 && !fresh.next())
        }
        try store.erase()
        try store.erase()
        let missing = try fresh.restore(from: store)
        precondition(!missing)
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: false)
        reject { try store.erase() }
        reject { _ = try fresh.restore(from: store) }
        print("PASS manual snapshot, disconnect/restart, fresh approval, late cancel, corruption, deletion")
    }
}
