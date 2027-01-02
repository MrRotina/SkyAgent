import Foundation

@main @MainActor enum HomeDrafts {
    static func main() {
        var home = TaskHome()
        let raw = "  visual click red  "
        home.input = raw
        home.submit()
        let first = home.request!
        precondition(first.draft == raw && home.recentDrafts.map(\.text) == [raw])
        home.restoreDraft(home.recentDrafts[0].id)
        precondition(home.input.isEmpty && home.request?.id == first.id)
        home.request = nil // The operator closed the task; nothing auto-resumes.
        home.offerAdvisor = true
        home.interpretationError = "old failure"
        home.restoreDraft(home.recentDrafts[0].id)
        precondition(home.input == raw && home.request == nil && !home.offerAdvisor && home.interpretationError == nil)
        home.submit()
        precondition(home.request!.id != first.id && home.request!.instruction == nil && home.request!.ollama == nil && home.request!.stepImage == nil && !home.request!.allowsLayoutAdvice)
        precondition(home.recentDrafts.count == 1)
        home.edit(first.id) // An old sheet cannot close/replace the new task.
        precondition(home.request != nil && home.input.isEmpty)
        home.edit(home.request!.id)
        precondition(home.request == nil && home.input == raw)
        print("PASS task close/edit/recover: exact user text, new request, no old planner or grant")

        home.input = ""
        for i in 0..<7 {
            home.input = "visual scroll blue \(i)"
            home.submit()
            home.request = nil
        }
        precondition(home.recentDrafts.count == 5 && home.recentDrafts.first!.text.hasSuffix("6") && home.recentDrafts.last!.text.hasSuffix("2"))
        let old = home.recentDrafts.last!.id
        home.input = "do not overwrite"
        home.restoreDraft(old)
        precondition(home.input == "do not overwrite" && home.request == nil)
        home.input = String(repeating: "界", count: 1400)
        home.submit()
        precondition(home.recentDrafts.count == 5 && home.recentDrafts.first!.text.hasSuffix("6"))
        home.request = nil
        home.input = ""
        home.clearDrafts()
        home.restoreDraft(old)
        precondition(home.recentDrafts.isEmpty && home.input.isEmpty && home.request == nil)
        precondition(TaskHome().recentDrafts.isEmpty)
        print("PASS five-entry/4096-byte bounds, dedup, clear, unknown ID and input preservation")

        var source = UUID(), sequence = 1, reads = 0
        let now = Date()
        let window = WorkspaceReading.Window(pid: 42, number: 7, bounds: CGRect(x: 0, y: 0, width: 900, height: 500))!
        let feed: WindowQuery.Feed = { query in
            reads += 1
            guard let regions = query.regions([("REPORT", CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1), Float(1))]) else { return nil }
            return WorkspaceReading(source: source, sequence: sequence, timestamp: now, losses: 0, window: window, regions: regions)
        }
        let resolve: WindowInstruction.Resolver = { try WindowInstruction(text: $0, labels: ["REPORT"], feed: feed, now: now) }
        home.input = "请点一下 REPORT"
        home.selectedWindow(using: resolve, readOnly: true)
        let prior = home.request!
        precondition(prior.draft == "请点一下 REPORT" && prior.instruction!.source == source && reads == 1)
        let draft = home.recentDrafts[0].id
        home.request = nil
        source = UUID(); sequence += 1
        home.restoreDraft(draft)
        precondition(home.request == nil && reads == 1) // Restore never reads a window.
        home.selectedWindow(using: nil, readOnly: true)
        precondition(home.request == nil && home.input == prior.draft && reads == 1)
        home.selectedWindow(using: resolve, readOnly: true)
        precondition(home.request!.id != prior.id && home.request!.instruction!.source == source && home.request!.instruction!.source != prior.instruction!.source && reads == 2)
        precondition(!home.request!.allowsLayoutAdvice && home.request!.ollama == nil && home.request!.stepImage == nil)
        print("PASS restore does not read/rebind/replay; fresh source requires explicit new resolution")
    }
}
