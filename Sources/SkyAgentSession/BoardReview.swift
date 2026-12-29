#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import SwiftUI

/// Pin the dedicated capture generation. A newer observation may keep the
/// source alive, but cannot extend the Lab plan's own ten-second expiry.
@MainActor private final class SourceLease {
    let feed: SyntheticFeed
    let epoch: UUID
    var stamp: Date
    var revoked = false

    init(_ reading: SyntheticReading, feed: @escaping SyntheticFeed) {
        epoch = reading.epoch
        stamp = reading.timestamp
        self.feed = feed
    }

    func valid() -> Bool {
        guard !revoked, let reading = feed(), reading.fresh,
              reading.epoch == epoch, reading.timestamp >= stamp else {
            revoked = true
            return false
        }
        stamp = reading.timestamp
        return true
    }
}

@MainActor final class BoardReview: ObservableObject {
    @Published private(set) var phase = BoardTask.Phase.idle
    @Published private(set) var message = "请先启动专用合成采集并启用本地 OCR。"
    private(set) var task: BoardTask?
    private var lease: SourceLease?
    private let feed: SyntheticFeed
    private var nextAllowed = 0.0
    var canAdvance: Bool { phase == .ready && ProcessInfo.processInfo.systemUptime >= nextAllowed }
    var token: UUID? { task?.token }
    var completed: Int { task?.verified.count ?? 0 }
    var stamp: Date? { lease?.stamp }

    init(feed: @escaping SyntheticFeed) { self.feed = feed }

    func begin() {
        guard task == nil, phase == .idle, let reading = feed(), reading.fresh else { return }
        let lease = SourceLease(reading, feed: feed)
        let task = BoardTask(current: { lease.valid() })
        self.lease = lease
        self.task = task
        task.replace(BoardTask.Step.allCases)
        refresh()
    }

    func refresh() {
        guard let task = task, phase != .stopped, phase != .complete, phase != .failed else { return }
        guard lease?.valid() == true else { stop("来源已改变或观察失效，已停止。"); return }
        task.poll()
        phase = task.phase
        switch phase {
        case .review: message = "请核对并确认本步。"
        case .ready: message = "已确认，等待手动执行。"
        case .pending: message = "正在验证内存画板回执。"
        case .failed: message = "步骤被拒绝或验证失败。请关闭后重新审核。"
        case .complete: message = "四步回执均已验证。"
        default: break
        }
    }

    func confirm(_ id: UUID) {
        refresh()
        guard phase == .review, task?.confirm(id) == true else { return }
        refresh()
    }

    func advance(_ id: UUID) {
        refresh()
        guard canAdvance, token == id else { return }
        if task?.advance(id) == true { nextAllowed = ProcessInfo.processInfo.systemUptime + 0.5 }
        refresh()
    }

    func stop(_ reason: String = "已停止，关闭后可重新审核。") {
        lease?.revoked = true
        task?.stop()
        phase = .stopped
        message = reason
    }
}

@MainActor struct BoardReviewPanel: View {
    @StateObject private var review: BoardReview
    let stopCapture: (@MainActor () -> Void)?
    init(feed: @escaping SyntheticFeed, stopCapture: (@MainActor () -> Void)?) {
        _review = StateObject(wrappedValue: BoardReview(feed: feed))
        self.stopCapture = stopCapture
    }
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let token = review.token
        VStack(alignment: .leading, spacing: 12) {
            Text("SkyAgent Synthetic · 仅内存模拟").font(.headline)
            Text("仅校验合成来源和观察时间，不控制窗口。每步限 10 秒，执行间隔至少 0.5 秒。")
            if let stamp = review.stamp { Text("最近观察 \(stamp.formatted())") }
            ForEach(Array(["中心标记 (160, 80)", "中心滚动 2 行", "填入固定样本 Sample A", "Shift + → 250 毫秒"].enumerated()), id: \.offset) { index, label in
                HStack {
                    Text(label)
                    Spacer()
                    Text(index < review.completed ? "回执通过" : (index == review.completed && token != nil ? "当前" : "未执行"))
                }
            }
            Text(review.message).foregroundStyle(.secondary)
            HStack {
                Button("确认本步") { if let id = token { review.confirm(id) } }.disabled(review.phase != .review)
                Button("执行本步") { if let id = token { review.advance(id) } }.disabled(!review.canAdvance)
                Button("停止任务") { review.stop() }.keyboardShortcut(.escape, modifiers: [])
                if let stop = stopCapture { Button("停止采集") { review.stop(); stop() } }
                Spacer()
                Button("关闭") { review.stop(); dismiss() }
            }
        }.padding(22).frame(width: 560)
        .task {
            review.begin()
            while !Task.isCancelled && [.review, .ready, .pending].contains(review.phase) {
                do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
                review.refresh()
            }
        }
        .onDisappear { review.stop() }
    }
}
