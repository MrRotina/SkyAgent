import SwiftUI

/// No executor, model, credential or archive reference. A review never returns an action token.
@MainActor final class ReadOnlyWindowReview: ObservableObject {
    enum State { case waiting, ready, reviewed, stopped }
    @Published private(set) var state = State.waiting
    @Published private(set) var rows = [String]()
    @Published private(set) var status = "等待同一窗口的新观察核对位置…"
    @Published private(set) var observation = ""
    private var read: (() -> WorkspaceReading?)?
    private var previous: WorkspaceReading?
    private var targets = [WorkspacePlan]()
    private var query: WindowQuery?

    init(_ instruction: WindowInstruction, feed: WindowQuery.Feed?) {
        let initial = instruction.baseline
        guard let query = WindowQuery(instruction.canonical),
              let program = query.program.ordered(from: 0, in: initial),
              let feed = feed else { stop("已失去选定窗口。"); return }
        let bound = instruction.bind(feed)
        self.query = query
        read = { bound(query) }
        previous = initial
        targets = program.goals.compactMap { WorkspacePlan.local($0, initial) }
        if targets.isEmpty || targets.count != program.goals.count { stop("目标不完整。") }
    }

    func stop(_ reason: String = "建议已停止。") {
        read = nil
        previous = nil
        query = nil
        targets.removeAll()
        rows.removeAll()
        observation = ""
        state = .stopped
        status = reason
    }

    func update(now: Date = Date()) {
        guard state != .stopped else { return }
        guard let frame = read?(), let window = frame.window, let last = previous, let query = query else {
            stop("窗口、来源或可见文字已变化。请重新提交任务。"); return
        }
        guard (0...1).contains(now.timeIntervalSince(frame.timestamp)),
              frame.sequence >= last.sequence, (0...1).contains(frame.timestamp.timeIntervalSince(last.timestamp)),
              (frame.sequence == last.sequence) == (frame.timestamp == last.timestamp),
              frame.sequence - last.sequence <= 1, frame.losses == last.losses else {
            stop("观察过期或不连续，已撤销建议。"); return
        }
        guard let ordered = query.program.ordered(from: 0, in: frame),
              ordered.goals == targets.map({ $0.goal }),
              targets.allSatisfy({ $0.matches(frame) }) else {
            stop("目标移动、缺失或有歧义，已撤销建议。"); return
        }
        guard frame.sequence > last.sequence else { return }
        previous = frame
        observation = "窗口 #\(window.number) · 观察 #\(frame.sequence) · " +
            frame.timestamp.formatted(date: .omitted, time: .standard)
        rows = targets.compactMap { item in
            guard let box = frame.target(item.goal.label) else { return nil }
            let action: String
            switch item.goal.intent {
            case .click: action = "点击"
            case .scroll(let n): action = "点击后向下滚动 \(n) 行"
            case .enter(let sample, let select): action = "点击后输入 \(sample)" + (select ? " 并选中" : "")
            }
            return query.title(item.goal.label) + " · " + action +
                "\n中心距窗口左侧 \(Int(box.midX * 100))%，距顶部 \(Int(box.midY * 100))%"
        }
        if state == .waiting {
            state = .ready
            status = "目标已连续核对。审阅不会触发操作。"
        }
    }

    func acknowledge(now: Date = Date()) {
        guard state == .ready else { return }
        update(now: now)
        guard state == .ready else { return }
        state = .reviewed
        status = "已审阅，未执行。继续监测目标变化。"
    }
}

@MainActor struct ReadOnlyWindowPanel: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var review: ReadOnlyWindowReview
    private let stopCapture: (@MainActor () -> Void)?
    private let edit: @MainActor () -> Void
    init(instruction: WindowInstruction, feed: WindowQuery.Feed?, stopCapture: (@MainActor () -> Void)?, edit: @escaping @MainActor () -> Void) {
        _review = StateObject(wrappedValue: ReadOnlyWindowReview(instruction, feed: feed))
        self.stopCapture = stopCapture
        self.edit = edit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("本地只读建议").font(.title2.bold())
            Text(review.status)
            if !review.observation.isEmpty {
                Text(review.observation).font(.caption).monospacedDigit()
            }
            ForEach(review.rows.indices, id: \.self) { index in
                Text("\(index + 1). " + review.rows[index]).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if review.state == .ready {
                    Button("标记已审阅") { review.acknowledge() }
                }
                Button("修改任务") { review.stop(); edit(); dismiss() }
                Spacer()
                if let stopCapture = stopCapture {
                    Button("停止采集") { review.stop("已请求停止采集。"); stopCapture(); dismiss() }
                }
                Button("关闭建议，保留采集") { review.stop(); dismiss() }
            }
        }
        .padding(20).frame(width: 510)
        .task {
            while !Task.isCancelled && review.state != .stopped {
                review.update()
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        .onDisappear { review.stop() }
    }
}
