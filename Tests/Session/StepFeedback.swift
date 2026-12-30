import Foundation
import SkyAgentModels

private actor Planner: WindowStepProvider {
    enum Mode { case normal, wait, stop, slow, forbidden, malformed(String) }
    nonisolated let location: Location
    nonisolated let capabilities: Set<Capability> = [.observation, .structured]
    private let mode: Mode
    private(set) var history = [WindowStepOffer]()
    init(_ mode: Mode) {
        self.mode = mode
        if case .forbidden = mode { location = .cloud } else { location = .mock }
    }
    func decide(_ offer: WindowStepOffer) async throws -> Data {
        history.append(offer)
        let data = try offer.reply(.propose)
        precondition(!String(decoding: data, as: UTF8.self).contains("REPORT"))
        switch mode {
        case .normal: return data
        case .wait: return try offer.reply(.observe)
        case .stop: return try offer.reply(.stop)
        case .slow:
            try? await Task.sleep(nanoseconds: 90_000_000)
            return data // deliberately ignore cancellation
        case .forbidden: fatalError("network provider invoked")
        case .malformed(let key):
            var object = try JSONSerialization.jsonObject(with: data) as! [String:Any]
            var body = object["offer"] as! [String:Any]
            body[key] = key == "x" ? 17 as Any : "unexpected"
            object["offer"] = body
            return try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
        }
    }
}

@main @MainActor enum StepFeedback {
    static func main() async throws {
        var now = 1.0, sequence = 1, source = UUID(), duplicate = false
        let date = { Date(timeIntervalSince1970: now) }
        let window = WorkspaceReading.Window(pid: 99, number: 22, bounds: CGRect(x: 30, y: 35, width: 900, height: 500))!
        let feed: WindowQuery.Feed = { query in
            var items: [(String,CGRect,Float)] = [("REPORT",CGRect(x:0.1,y:0.1,width:0.2,height:0.1),1)]
            if duplicate { items.append(("REPORT",CGRect(x:0.6,y:0.1,width:0.2,height:0.1),1)) }
            guard let regions = query.regions(items) else { return nil }
            return WorkspaceReading(source: source, sequence: sequence, timestamp: date(), losses: 0, window: window, regions: regions)
        }
        func advance(_ r: WorkspaceReview) {
            now += 0.54; sequence += 1; r.poll()
        }
        func settle(_ r: WorkspaceReview) async throws {
            for _ in 0..<400 {
                r.poll()
                if !r.draining && r.phase != .planning && !(r.phase == .review && r.token == nil) { return }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            fatalError(r.message)
        }
        func start(_ p: Planner) async throws -> WorkspaceReview {
            let task = try WindowInstruction(text: "请在 REPORT 输入 B 并选中", labels: ["REPORT"], feed: feed, now: date())
            let r = WorkspaceReview(task.canonical, feed: { nil }, windowFeed: task.bind(feed),
                                    stepProvider: p, clock: { now }, date: date)
            r.begin(); advance(r)
            for _ in 0..<400 where r.phase == .planning { try await Task.sleep(nanoseconds: 1_000_000); r.poll() }
            return r
        }
        let p = Planner(.normal), r = try await start(p)
        for i in 0..<3 {
            try await settle(r)
            guard let token = r.token else { fatalError(r.message) }
            let history = await p.history
            precondition(history.count == i+1 && history[i].verified.count == i && history[i].observation == sequence)
            precondition(history[i].source == source && history[i].allowed.contains(history[i].tool))
            if i > 0 { precondition(history[i].verified.last?.observation == sequence) }
            r.approve(token); try await settle(r)
            precondition(r.phase == .checking && r.token == nil)
            advance(r)
        }
        precondition(r.phase == .complete && r.completed == 3 && r.released)
        print("PASS three distinct approvals with new-frame evidence and verified prefixes 0/1/2")
        for key in ["tool","x","target","source","frame","verified","allowed","extra"] {
            let bad = try await start(Planner(.malformed(key)))
            try await settle(bad)
            precondition(bad.phase == .failed && bad.completed == 0 && bad.token == nil)
        }
        for mode in [Planner.Mode.forbidden, .stop] {
            let bad = try await start(Planner(mode))
            try await settle(bad)
            precondition(!bad.active && bad.token == nil)
        }
        duplicate = true
        do { _ = try await start(Planner(.normal)); fatalError("ambiguous") } catch {}
        duplicate = false
        print("PASS ambiguous target, eight altered payloads, cloud exclusion and provider stop")
        let wait = try await start(Planner(.wait))
        for i in 1...3 {
            try await Task.sleep(nanoseconds: 15_000_000)
            wait.poll(); precondition(wait.token == nil && wait.stepRequests == i)
            if i < 3 { advance(wait) }
        }
        precondition(wait.phase == .failed)
        for i in 0...2 {
            let slow = Planner(.slow), late = try await start(slow)
            for _ in 0..<100 {
                if await slow.history.count > 0 { break }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            let began = await slow.history.count
            precondition(began == 1 && late.token == nil)
            if i == 0 { late.stop() } else if i == 1 { source = UUID(); advance(late) }
            else { now += 1.6; sequence += 1; late.poll() }
            try await Task.sleep(nanoseconds: 100_000_000)
            precondition(!late.active && late.token == nil && late.completed == 0)
        }
        let unknown = try await start(Planner(.normal))
        try await settle(unknown)
        unknown.approve(unknown.token!); try await settle(unknown)
        unknown.stop(); advance(unknown)
        precondition(unknown.requiresReconciliation && unknown.stepRequests == 1 && unknown.token == nil)
        print("PASS bounded observation, cancellation, source change, timeout, uncertain effect without replay")
    }
}
