import SkyAgentModels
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
        blocked!.resume(returning: Receipt(turn: latest!, verified: true, outcome: .expected(latest!)))
        blocked = nil
    }
}

@MainActor struct Fixture: SessionProvider {
    let fault: Int
    func evaluate(_ turn: Turn) async throws -> Receipt {
        if fault == 1 { throw SessionFailure.offline }
        if fault == 2 { throw SessionFailure.invalid }
        let wrong = Turn(id: UUID(), goal: turn.goal, index: turn.index, step: turn.step)
        return Receipt(turn: fault == 3 ? wrong : turn, verified: fault != 4, outcome: fault == 5 ? .delta(999) : .expected(turn))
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
        await homeProposal()
        var home = TaskHome()
        precondition(!home.diagnostics && !home.canSubmit)
        home.input = "  "
        home.submit()
        precondition(home.request == nil)
        home.input = "检查 2"
        home.submit()
        let first = home.request!
        precondition(home.input.isEmpty && !home.canSubmit)
        home.diagnostics = true
        home.input = "标记中心"
        home.submit()
        home.openArchive()
        precondition(home.request?.id == first.id && first.text == "检查 2")
        let review = Session(provider: Fixture(fault: 0))
        precondition(review.submit(first.text))
        await review.awaitPlan()
        precondition(review.phase == .review && !review.next() && review.completed == 0)
        home.request = nil
        home.openArchive()
        precondition(home.request?.text == "" && home.input == "标记中心")
        home.request = nil
        home.input = "检查\n执行"
        home.submit()
        precondition(!review.submit(home.request!.text) && review.phase == .review)
        print("PASS home defaults, single submission, manual review, archive and invalid input")

        await boardChecks()
        await reviewChecks()
        await dynamicChecks()
        await windowChecks()
        await channelChecks()
        await routedPlan()
        let results = Session(provider: OfflineProvider(delayNS: 1))
        for goal in ["比较 4", "检查 5"] {
            precondition(results.submit(goal) && results.feedback == nil)
            await results.awaitPlan()
            results.confirm(results.planID)
            while results.next() { await wait { results.phase != .pending } }
            precondition(results.phase == .complete && results.result(at: 0) == "合成值 A = 40，B = 45")
            if goal == "比较 4" {
                precondition(results.result(at: 7) == "B − A = -1" && results.feedback == "本次比较 4 轮，差值最小 -1，最大 5")
            } else {
                precondition(results.result(at: 9) == "A ≥ 50" && results.feedback == "本次检查 5 轮，A ≥ 50 共 1 轮")
            }
            results.clear()
            precondition(results.feedback == nil && results.result(at: 0) == nil)
        }
        print("PASS synthetic pairs, signed differences, threshold totals and result clearing")
        await textTasks()
        try await recovery()
        let voice = Session(provider: Fixture(fault: 0))
        voice.plan(.inspect)
        await voice.awaitPlan()
        let stale = voice.planID
        voice.simulatedSpeech("确认计划")
        precondition(!voice.next())
        voice.simulatedSpeech("改为比较")
        await voice.awaitPlan()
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
        await voice.awaitPlan()
        precondition(voice.phase == .stopped && voice.evidence.isEmpty)
        voice.clear()
        voice.confirm(stale)
        precondition(voice.phase == .idle && !voice.next())
        print("PASS plan-bound confirmation, transcript allowlist, reconnect before approval, stop latch")
        let delayed = Delayed()
        let limited = Session(provider: delayed, timeoutMS: 50)
        let ui = Console(limited)
        precondition(ui.handle("inspect").hasPrefix("planning"))
        await limited.awaitPlan()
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
            await s.awaitPlan()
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
                precondition(s.phase == .review && !s.next() && p.calls == 1)
                s.confirm(s.planID)
            }
            if interruption <= 1 {
                s.resume()
                precondition(s.phase == .ready && p.calls == 1)
            }
            await s.awaitPlan()
            if interruption == 2 { precondition(s.goal == .compare && s.phase == .review) }
            if interruption == 3 { s.plan(.compare); precondition(s.phase == .stopped) }
            s.clear()
            precondition(s.goal == nil && s.evidence.isEmpty && s.phase == .idle)
        }
        print("PASS interruption, disconnect, replacement, stop, clear, late response. Max synchronous invalidation ns", maxNS)
        for fault in 1...5 {
            let s = Session(provider: Fixture(fault: fault))
            s.plan(.inspect)
            await s.awaitPlan()
            s.confirm(s.planID)
            precondition(s.next())
            await wait { s.phase != .pending }
            precondition(s.phase == (fault == 1 ? .disconnected : .failed))
            precondition(!s.next() && s.evidence.isEmpty)
        }
        let s = Session(provider: Fixture(fault: 0))
        s.plan(.compare, rounds: 11)
        await s.awaitPlan()
        precondition(s.phase == .failed && !s.next())
        s.plan(.compare, rounds: 10)
        await s.awaitPlan()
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
        await source.awaitPlan()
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
        await fresh.awaitPlan()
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
        precondition(fresh.result(at: 0) == nil && fresh.feedback?.hasPrefix("存档 1 步未计入") == true)
        reject { _ = try fresh.restore(from: store) }
        fresh.clear()
        let slow = Delayed()
        let active = Session(provider: slow)
        active.plan(.compare, rounds: 10)
        await active.awaitPlan()
        active.confirm(active.planID)
        precondition(active.next())
        await wait { slow.blocked != nil }
        try active.save(to: store)
        slow.release()
        await wait { !active.draining }
        let restored = try fresh.restore(from: store)
        await fresh.awaitPlan()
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

extension Checks {
    static func textTasks() async {
        let s = Session(provider: Fixture(fault: 0))
        precondition(s.submit("检查 2"))
        await s.awaitPlan()
        precondition(s.steps.count == 5)
        let original = s.planID
        for bad in ["", "比较 0", "检查 11", "检查 +2", "mark 2", "mark;stop", "confirm", "标记中心 1", "检查\n执行", String(repeating: " ", count: 65)] {
            precondition(!s.submit(bad) && s.planID == original)
        }
        precondition(s.submit("标记中心"))
        await s.awaitPlan()
        precondition(s.steps == [.sample, .mark, .summarize])
        s.confirm(original)
        precondition(!s.next())
        s.confirm(s.planID)
        precondition(!s.canSave)
        for index in 0...2 {
            precondition(s.next() && !s.next())
            await wait { s.phase != .pending }
            precondition(s.completed == index + 1)
        }
        precondition(s.phase == .complete && !s.next())
        let b = SessionBoard()
        precondition(!b.commitCenter())
        b.prepare()
        precondition(b.commitCenter() && !b.commitCenter())
        b.prepare()
        precondition(!b.commitCenter())
        let delayed = Delayed()
        let cancel = Session(provider: delayed)
        cancel.plan(.mark)
        await cancel.awaitPlan()
        cancel.confirm(cancel.planID)
        precondition(cancel.next())
        await wait { delayed.blocked != nil }
        delayed.release()
        await wait { cancel.phase == .ready }
        precondition(cancel.next())
        await wait { delayed.blocked != nil }
        cancel.stop()
        delayed.release()
        await wait { !cancel.draining }
        precondition(cancel.completed == 1 && cancel.phase == .stopped && !cancel.submit("mark"))
        let failed = Session(provider: Fixture(fault: 3))
        failed.plan(.mark)
        await failed.awaitPlan()
        let id = failed.planID
        failed.confirm(id)
        precondition(failed.next())
        await wait { failed.phase == .failed }
        failed.reviewAgain()
        await failed.awaitPlan()
        failed.confirm(id)
        precondition(failed.phase == .review && !failed.next() && failed.completed == 0)
        print("PASS strict text goals, reviewed mock mark, single use, stop and fresh review")
    }
}

extension Checks {
    static func routedPlan() async {
        let transport = MockTransport(script: [.malformed, .success])
        let s = Session(provider: Fixture(fault: 0), planner: MockProvider(transport: transport))
        precondition(s.submit("mark"))
        let stale = s.planID
        s.confirm(stale)
        precondition(s.phase == .planning && !s.next())
        await s.awaitPlan()
        let count = await transport.attempts
        precondition(count == 1 && s.phase == .failed && s.steps.isEmpty && !s.next())
        s.reviewAgain()
        await s.awaitPlan()
        s.confirm(stale)
        let after = await transport.attempts
        precondition(after == 2 && s.phase == .review && s.observation == .described && !s.next())
        precondition(!s.accepts(.init(ticket: s.planID, intent: .mark, observation: .described,
                                     operations: [.sample, .mark, .mark])))
        precondition(!s.accepts(.init(ticket: stale, intent: .mark, observation: .described,
                                     operations: [.sample, .mark, .summarize])))
        s.plan(.inspect)
        s.plan(.compare, rounds: 2)
        await s.awaitPlan()
        precondition(s.observation == .changed && s.steps == [.sample, .compare, .sample, .compare, .summarize])
        precondition(!s.accepts(.init(ticket: s.planID, intent: .compare, observation: .changed,
                                     operations: [.sample, .mark, .sample, .compare, .summarize])))
        s.plan(.inspect)
        s.connectivity(false)
        s.connectivity(true)
        precondition(s.phase == .failed && !s.next())
        s.reviewAgain()
        await s.awaitPlan()
        precondition(s.phase == .review && s.observation == .described)
        s.plan(.mark)
        s.stop()
        await Task.yield()
        precondition(s.phase == .stopped && s.observation == nil && !s.next())
        s.clear()
        precondition(s.phase == .idle && s.steps.isEmpty)
        print("PASS M3 mock planning, malformed reply, explicit retry, injected mark, stale approval, replacement, disconnect and stop")
    }
}

@MainActor private struct WrongGeneration: SessionTransport {
    func exchange(_ request: SessionPacket<Turn>) async throws -> SessionPacket<Receipt> {
        let turn = request.value
        return SessionPacket(generation: UUID(), value: Receipt(turn: turn, verified: true, outcome: .expected(turn)))
    }
}

extension Checks {
    static func channelChecks() async {
        let turn = Turn(id: UUID(), goal: .inspect, index: 0, step: .sample)
        let slow = Delayed()
        let link = SessionChannel(InMemoryTransport(provider: slow))
        let first = link.generation!
        let old = Task { try? await link.exchange(turn, generation: first) }
        await wait { slow.blocked != nil }
        link.setOnline(false)
        precondition(link.generation == nil)
        link.setOnline(true)
        let second = link.generation!
        link.setOnline(true)
        precondition(first != second && link.generation == second)
        slow.release()
        let late = await old.value
        let stale = try? await link.exchange(turn, generation: first)
        precondition(late == nil && stale == nil && slow.calls == 1)
        let invalid = SessionChannel(WrongGeneration())
        let forged = try? await invalid.exchange(turn, generation: invalid.generation!)
        precondition(forged == nil)
        let session = Session(provider: slow)
        session.plan(.inspect)
        await session.awaitPlan()
        session.confirm(session.planID)
        precondition(session.next())
        await wait { slow.blocked != nil }
        let oldPlan = session.planID
        session.connectivity(false)
        session.connectivity(true)
        session.resume()
        precondition(session.phase == .review && !session.next())
        slow.release()
        await wait { !session.draining }
        precondition(session.completed == 0 && slow.calls == 2 && !session.next())
        session.confirm(oldPlan)
        precondition(!session.next())
        session.confirm(session.planID)
        precondition(session.next())
        await wait { slow.blocked != nil }
        slow.release()
        await wait { session.phase == .ready }
        precondition(session.completed == 1 && slow.calls == 3)
        print("PASS connection generation, stale dispatch, late reply, mismatched envelope and explicit resume")
    }
}

extension Checks {
    static func windowChecks() async {
        let epoch = UUID()
        let source: SyntheticFeed = { SyntheticReading(epoch: epoch, timestamp: Date(), changes: 4) }
        let absent = Session(provider: Fixture(fault: 0))
        for invalid in [nil, SyntheticReading(epoch: epoch, timestamp: Date(), changes: 0),
                        SyntheticReading(epoch: epoch, timestamp: Date(timeIntervalSinceNow: -4), changes: 1)] {
            absent.windowMark { invalid }
            precondition(absent.phase == .failed && !absent.next())
        }
        for fault in 0...5 {
            let slow = Delayed()
            let session = Session(provider: slow)
            var active = epoch
            session.windowMark { SyntheticReading(epoch: active, timestamp: Date(), changes: 3) }
            await session.awaitPlan()
            let id = session.planID
            precondition(session.phase == .review && session.observation == .changed)
            session.confirm(id)
            precondition(session.next())
            await wait { slow.blocked != nil }
            slow.release()
            await wait { session.phase == .ready }
            precondition(session.evidence.first?.outcome == .changes(3))
            precondition(session.next())
            await wait { slow.blocked != nil }
            switch fault {
            case 0: session.pause()
            case 1: session.connectivity(false); session.connectivity(true)
            case 2: session.plan(.compare)
            case 3: session.stop()
            case 4: active = UUID()
            default: session.clear()
            }
            slow.release()
            await wait { !session.draining }
            await session.awaitPlan()
            precondition(!session.evidence.contains { $0.turn.step == .mark } && !session.next())
            if fault == 0 { session.resume() }
            if fault == 1 { session.reviewAgain() }
            if fault < 2 {
                await session.awaitPlan()
                session.confirm(id)
                precondition(session.phase == .review && !session.next())
            }
        }
        let ok = Session(provider: OfflineProvider(delayNS: 1))
        ok.windowMark(source)
        await ok.awaitPlan()
        ok.confirm(ok.planID)
        while ok.next() { await wait { ok.phase != .pending } }
        precondition(ok.phase == .complete && ok.completed == 3 && ok.evidence[1].outcome == .mark)
        print("PASS fresh change to mock plan, six interrupted mark paths, fresh review, one memory mark")
    }

    static func dynamicChecks() async {
        let epoch = UUID()
        let start = Date(timeIntervalSinceNow: -0.5)
        var reading: SyntheticReading? = .init(epoch: epoch, timestamp: start, changes: 3)
        let slow = Delayed()
        let task = Session(provider: slow)
        task.windowMark { reading }
        await task.awaitPlan()
        let plan = task.planID
        for n in 1...100 {
            reading = .init(epoch: epoch, timestamp: start.addingTimeInterval(Double(n) / 1000), changes: n % 64)
            task.pollWindow()
        }
        precondition(task.phase == .review && task.replacedReadings == 100 && !task.next())
        task.confirm(plan)
        precondition(task.next())
        await wait { slow.blocked != nil }
        precondition(slow.latest?.changes == 3)
        slow.release()
        await wait { task.phase == .ready }
        precondition(task.next())
        await wait { slow.blocked != nil }
        reading = .init(epoch: epoch, timestamp: start.addingTimeInterval(0.3), changes: 4)
        task.pollWindow()
        reading = .init(epoch: epoch, timestamp: start.addingTimeInterval(0.2), changes: 4)
        task.pollWindow()
        precondition(task.phase == .failed && task.draining && !task.next())
        slow.release()
        await wait { !task.draining }
        precondition(task.completed == 1 && task.evidence.first?.turn.step == .sample)
        task.reviewAgain()
        await task.awaitPlan()
        task.confirm(plan)
        precondition(task.phase == .review && !task.next())
        reading = nil
        task.pollWindow()
        precondition(task.phase == .failed)
        task.stop()
        task.pollWindow()
        precondition(task.phase == .stopped)
        let reused = Session(provider: slow)
        reading = .init(epoch: epoch, timestamp: Date(), changes: 3)
        reused.windowMark { reading }
        await reused.awaitPlan()
        reused.confirm(reused.planID)
        precondition(reused.next())
        await wait { slow.blocked != nil }
        slow.release()
        await wait { reused.phase == .ready }
        precondition(reused.next())
        await wait { slow.blocked != nil }
        try? await Task.sleep(nanoseconds: 2_050_000_000)
        reading = .init(epoch: epoch, timestamp: Date(), changes: 5)
        slow.release()
        await wait { reused.phase == .failed }
        precondition(reused.completed == 1 && !reused.next())
        print("PASS newer observation cannot renew an expired in-flight mark")
        print("PASS 100 coalesced updates, frozen approval, rollback during mark, source loss and stop")
    }
}

extension Checks {
    static func boardChecks() async {
        var now = 10.0
        let task = BoardTask(clock: { now })
        let console = Console(Session(provider: OfflineProvider()), board: task)
        func send(_ command: String) -> String { console.handle(command) }
        func blocked(_ command: String) { precondition(send(command).hasPrefix("blocked ")) }
        precondition(!task.replace([]) && !task.replace([.click, .click]))
        precondition(send("board reverse").hasPrefix("board review"))
        let old = task.token!
        precondition(task.confirm(old))
        precondition(send("board").hasPrefix("board review"))
        precondition(!task.advance(old) && !task.confirm(old))
        let other = BoardTask()
        precondition(other.replace([.click]))
        blocked("confirm " + other.token!.uuidString)
        blocked("confirm")
        blocked("inspect")
        for (index, step) in BoardTask.Step.allCases.enumerated() {
            let token = task.token!.uuidString
            blocked("next " + token)
            precondition(send("confirm " + token).hasPrefix("board ready"))
            blocked("confirm " + token)
            precondition(send("next " + token).hasPrefix("board pending"))
            blocked("next " + token)
            await wait { !task.draining }
            let result = send("history")
            precondition(task.verified == Array(BoardTask.Step.allCases.prefix(index + 1)))
            precondition(result.contains(step.rawValue) && !result.contains("Sample A") && task.released)
            blocked("next " + token)
            blocked("board reverse")
            now += 1
        }
        precondition(task.phase == .complete)
        print("PASS console four reviewed receipts, cross-board token, replacement, duplicates and redaction")

        _ = send("clear")
        _ = send("board")
        let stale = task.token!
        precondition(task.confirm(stale))
        now += 11
        blocked("next " + stale.uuidString)
        precondition(task.status.contains("error=stale") && task.token == nil)
        blocked("board")
        blocked("next " + stale.uuidString)
        _ = send("clear")
        _ = send("board")
        let first = task.token!
        precondition(task.confirm(first) && task.advance(first))
        await wait { !task.draining }
        task.poll()
        let fast = task.token!
        precondition(task.confirm(fast) && !task.advance(fast))
        precondition(task.status.contains("error=rate") && task.verified == [.click])
        now += 1
        precondition(!task.advance(fast))
        for interrupt in ["pause", "stop", "disconnect"] {
            _ = send("clear")
            _ = send("board reverse")
            let id = task.token!
            precondition(task.confirm(id) && task.advance(id))
            await wait { !task.released }
            precondition(send(interrupt).hasPrefix("board stopped") && task.released)
            await wait { !task.draining }
            blocked("next " + id.uuidString)
            blocked("resume")
            precondition(task.verified.isEmpty && task.token == nil)
            now += 1
        }
        _ = send("clear")
        blocked("board")
        _ = send("connect")
        precondition(send("board").hasPrefix("board review") && task.verified.isEmpty)
        task.stop()
        print("PASS stale and rate failure consumed, pause/stop/disconnect release, fresh reconnect review")
    }
}

extension Checks {
    static func reviewChecks() async {
        let epoch = UUID()
        func reading(_ delta: Double = 0) -> SyntheticReading {
            SyntheticReading(epoch: epoch, timestamp: Date().addingTimeInterval(delta), changes: 1)
        }
        var source: SyntheticReading?
        let review = BoardReview { source }
        review.begin()
        precondition(review.token == nil)
        for bad in [reading(-3), reading(1)] {
            source = bad
            review.begin()
            precondition(review.token == nil)
        }
        source = reading()
        review.begin()
        let old = review.token!
        review.advance(old)
        precondition(review.phase == .review)
        review.confirm(old)
        source = SyntheticReading(epoch: UUID(), timestamp: Date(), changes: 1)
        review.advance(old)
        precondition(review.phase == .stopped && review.completed == 0)
        source = reading()
        review.begin()
        precondition(review.token == nil)
        for bad in [nil, reading(-3), reading(-0.5)] {
            source = reading()
            let stale = BoardReview { source }
            stale.begin()
            source = bad
            stale.confirm(stale.token!)
            precondition(stale.phase == .stopped && stale.token == nil)
        }
        print("PASS view model missing, stale, future, rollback, changed source and latched stop")
        for drop in [true, false] {
            var active = true
            let vm = BoardReview { active ? reading() : nil }
            vm.begin()
            for i in 0..<4 {
                let id = vm.token!
                vm.confirm(old)
                precondition(vm.phase == .review)
                vm.confirm(id)
                await wait { vm.canAdvance }
                vm.advance(id)
                vm.advance(id)
                if drop && i == 3 {
                    await wait { vm.task?.released == false }
                    active = false
                }
                await wait { vm.task?.draining == false }
                vm.refresh()
                precondition(vm.task?.released == true && vm.token != id)
            }
            precondition(vm.completed == (drop ? 3 : 4))
            precondition(vm.phase == (drop ? .stopped : .complete))
        }
        print("PASS view model four fresh receipts, duplicate refusal and mid-chord source loss")
    }
}

extension Checks {
    static func homeProposal() async {
        var home = TaskHome()
        home.input = "visual blue 3 B"
        home.submit()
        precondition(home.request?.visual == true && !home.diagnostics)
        let bad = HomeProposal("visual green 3 B")
        precondition(bad.review == nil && !bad.message.isEmpty)
        var now = 100.0
        let model = HomeProposal(home.request!.text, clock: { now })
        let first = model.review!
        let old = first.token!
        precondition(model.steps.count == 4 && model.steps[0].contains("239, 79"))
        precondition(!first.advance(old))
        model.revoke(paused: true)
        precondition(model.paused && first.phase == .stopped && first.released)
        model.rebuild()
        let active = model.review!
        model.approve(old)
        precondition(active.frame != first.frame && active.source != first.source &&
                     active.phase == .review && active.receipts.isEmpty)
        for i in 1...4 {
            model.approve(active.token!)
            await wait { !active.draining }
            active.refresh()
            precondition(active.receipts.count == i && active.released)
            if i < 4 {
                model.approve(active.token!)
                precondition(active.phase == .review)
            }
            now += 0.6
        }
        precondition(active.phase == .complete)
        print("PASS visual home route, strict syntax, preview, pause, fresh identities, rate and 4 receipts")
        let red = HomeProposal("visual red 1 A", clock: { now })
        let item = red.review!
        precondition(red.steps[0].contains("79, 79"))
        now += 11
        red.approve(item.token!)
        precondition(item.phase == .stopped && item.receipts.isEmpty)
        let queued = HomeProposal("visual red 1 A")
        let pending = queued.review!
        queued.approve(pending.token!)
        queued.revoke(paused: false)
        await wait { !pending.draining }
        precondition(queued.review == nil && !queued.paused && pending.released && pending.receipts.isEmpty)
        print("PASS visual home expiry and queued stop")
    }
}
