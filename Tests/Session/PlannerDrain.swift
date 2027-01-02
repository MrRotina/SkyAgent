import Foundation

/// Deliberately synchronous and cancellation-uncooperative. Only the test can
/// release each call, so results do not depend on sleeping for a guessed delay.
private final class HeldPlanner: LayoutProvider {
    private let lock = NSLock()
    private let releaseGate = DispatchSemaphore(value: 0)
    private var count = 0
    private var live = 0
    private var peak = 0
    var calls: Int { lock.lock(); defer { lock.unlock() }; return count }
    var maximumConcurrent: Int { lock.lock(); defer { lock.unlock() }; return peak }
    func release() { releaseGate.signal() }
    func propose(_ request: LayoutRequest) throws -> Data {
        lock.lock(); count += 1; live += 1; peak = max(peak, live); lock.unlock()
        defer { lock.lock(); live -= 1; lock.unlock() }
        guard releaseGate.wait(timeout: .now() + 5) == .success else { throw LayoutError.missing }
        return try LocalLayoutProvider().propose(request)
    }
}

@main @MainActor enum PlannerDrain {
    static func until(_ ready: () -> Bool) async throws {
        let end = Date().addingTimeInterval(3)
        while !ready() {
            guard Date() < end else { fatalError("worker did not reach expected state") }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }
    static func main() async throws {
        var time = 10.0, sequence = 1, x = 0.1
        let source = UUID()
        let feed: WorkspaceFeed = {
            WorkspaceReading(source: source, sequence: sequence, timestamp: Date(timeIntervalSince1970: time), losses: 0,
                regions: [.init(text: "SEARCH", bounds: CGRect(x: x, y: 0.1, width: 0.15, height: 0.1), confidence: 1)!])
        }
        func tick(_ review: WorkspaceReview) {
            time += 0.2; sequence += 1; review.poll()
        }
        func review(_ provider: HeldPlanner) -> WorkspaceReview {
            let r = WorkspaceReview("点击 搜索", feed: feed, provider: provider,
                clock: { time }, date: { Date(timeIntervalSince1970: time) })
            r.begin(); tick(r)
            return r
        }

        for mode in ["pause", "stop", "timeout"] {
            let provider = HeldPlanner()
            let current = review(provider)
            try await until { provider.calls == 1 }
            precondition(current.layoutBusy && current.phase == .planning && current.token == nil)
            if mode == "pause" { current.pause() }
            else if mode == "stop" { current.stop() }
            else { time += 2; sequence += 1; current.poll() }
            let terminal = current.phase
            precondition(terminal == (mode == "pause" ? .paused : mode == "stop" ? .stopped : .failed))
            precondition(current.layoutBusy && !current.canBegin && !current.editable && current.released && current.token == nil)
            current.begin()
            precondition(provider.calls == 1 && current.phase == terminal)
            provider.release()
            try await until { !current.layoutBusy }
            precondition(current.phase == terminal && current.token == nil && current.receipts.isEmpty && current.evidence.isEmpty)
            precondition(provider.maximumConcurrent == 1)
            if mode == "pause" { precondition(current.canBegin && current.editable) }
            if mode == "stop" { precondition(!current.canBegin) }
            print("PASS", mode, "revokes immediately, waits for real worker exit and discards late output")
        }

        let provider = HeldPlanner()
        let r = review(provider)
        try await until { provider.calls == 1 }
        x = 0.55; tick(r)
        precondition(r.phase == .locating && r.layoutBusy && r.replacements == 1)
        tick(r)
        precondition(r.phase == .locating && r.message.contains("正在退出") && provider.calls == 1)
        provider.release()
        try await until { !r.layoutBusy }
        precondition(r.token == nil && r.phase == .locating)
        tick(r)
        try await until { provider.calls == 2 }
        precondition(r.layoutBusy && provider.maximumConcurrent == 1)
        provider.release()
        try await until { !r.layoutBusy && r.phase == .review }
        precondition(r.token != nil && r.verified == 0 && r.receipts.isEmpty && r.released)
        r.stop()
        precondition(r.token == nil && r.phase == .stopped)
        print("PASS relocation waits without overlapping provider work; new frame needs fresh review")
    }
}
