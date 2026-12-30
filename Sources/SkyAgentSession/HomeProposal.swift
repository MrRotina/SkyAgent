#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import SwiftUI

/// Only a freshly generated memory board can enter this route.
@MainActor final class HomeProposal: ObservableObject {
    let goal: String
    @Published private(set) var review: ProposalReview?
    @Published private(set) var message = ""
    private(set) var steps = [String]()
    private let clock: () -> TimeInterval
    private let marker: MarkerSource
    private var lease: MarkerLease?
    private var next = 0.0
    private(set) var paused = false
    private(set) var waiting = false
    private(set) var replaced = false
    var follows: Bool { goal.hasPrefix("visual follow ") }
    var live: Bool { follows || goal.hasPrefix("visual live ") }
    private var retired: ProposalReview?

    init(_ goal: String, deferLive: Bool = false, marker: @escaping MarkerSource = { nil }, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.goal = goal
        self.marker = marker
        self.clock = clock
        if deferLive && live {
            waiting = true
            message = "准备好后读取专用合成窗口的新帧。审核期从取帧开始，丢帧即撤销。"
        } else { rebuild() }
    }

    func rebuild() {
        guard review == nil, retired?.draining != true, retired?.released != false else { return }
        paused = false
        retired = nil
        waiting = false
        replaced = false
        let prefix = follows ? "visual follow " : "visual live "
        let command = live ? "visual " + goal.dropFirst(prefix.count) : goal
        func preview(_ x: Int, _ y: Int, _ lines: Int?) {
            steps = ["点击 (\(x), \(y))"]
            if let n = lines { steps.append("在该点滚动 \(n) 行") }
        }
        if follows {
            guard goal.utf8.count <= 32, let source = marker() else {
                message = "需要正在运行的专用合成窗口。"
                return
            }
            lease = source
            source.follow(command, clock: clock) { [weak self, weak source] item, x, y, lines in
                guard let self = self, let source = source, self.lease === source else { item.stop(); return }
                if self.review != nil {
                    self.replaced = true
                    self.next = self.clock() + 0.75
                }
                self.steps = ["点击 (\(x), \(y))"]
                if let n = lines { self.steps.append("在该点滚动 \(n) 行") }
                self.review = item
            }
            if review == nil { message = "无法规划，请检查采集和指令，例如 visual follow click blue。" }
            return
        }
        if live {
            guard goal.utf8.count <= 32, let source = marker(),
                  let short = source.stage(command, clock: clock, preview: { preview($0, $1, $2) }) else {
                message = "请核对专用合成采集（640 或 960）和指令，例如 visual live click red 或 visual live scroll blue 3。"
                return
            }
            lease = source
            message = ""
            review = short
            return
        }
        let board = BoardTask(clock: clock)
        let frame = VisualFixture(source: board.boardID, time: clock())
        if let short = ProposalReview(goal: command, frame: frame, board: board, clock: clock,
                                      attached: { true }, preview: { preview($0, $1, $2) }) {
            message = ""
            review = short
            return
        }
        guard goal.utf8.count <= 32, let request = VisualRequest(goal, frame: frame),
              let data = try? RasterPlanner().propose(request),
              let staged = ProposalReview(data, request: request, board: board,
                  current: { (frame.source, frame.id) }, clock: clock),
              let plan = try? JSONDecoder().decode(VisualProposal.self, from: data),
              let x = plan.commands[0].x, let y = plan.commands[0].y, let ms = plan.commands[3].ms
        else {
            message = "任务格式错误。可用 visual click red、visual scroll blue 3 或 visual blue 3 B，颜色限 blue 或 red，滚动 1–8 行，样本限 A 或 B。"
            return
        }
        steps = ["点击 (\(x), \(y))", "在该点滚动 \(request.lines) 行",
                 "输入样本 \(request.sample)", "Shift + → 持续 \(ms) 毫秒"]
        message = ""
        review = staged
    }

    var interruption: String? { lease?.cause?.rawValue }
    func remaining(_ item: ProposalReview) -> Double { max(0, 10 - (clock() - item.captured)) }
    var cooling: Bool { clock() < next }

    func approve(_ id: UUID) {
        guard !cooling, let item = review, item.confirm(id) else { return }
        next = clock() + 0.51
        if !item.advance(id) { item.stop() }
    }

    func revoke(paused: Bool) {
        lease?.revoke()
        lease = nil
        if let item = review {
            item.stop()
            retired = item
            review = nil
        }
        waiting = false
        self.paused = paused
        steps = []
        message = paused ? "已暂停，原授权已撤销。重新规划会使用新画板，从第一步重新审核。" : "已停止，原授权已撤销。"
    }
}

@MainActor struct HomeProposalPanel: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: HomeProposal
    let stopCapture: (@MainActor () -> Void)?
    init(goal: String, marker: @escaping MarkerSource, stopCapture: (@MainActor () -> Void)?) {
        self.stopCapture = stopCapture
        _model = StateObject(wrappedValue: HomeProposal(goal, deferLive: true, marker: marker))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("视觉计划 · 离线模拟").font(.title2.bold())
            Text("仅限 320 × 160 合成内存画板。无云请求，不控制系统。")
            if let item = model.review {
                ReviewSteps(model: model, item: item).id(item.ticket)
            } else {
                Text(model.message).foregroundStyle(.orange)
                if model.waiting {
                    Button("读取新帧并审核") { model.rebuild() }
                } else if model.paused {
                    Button("重新规划并审核") { model.rebuild() }
                }
            }
            HStack {
                Button("停止", role: .destructive) { model.revoke(paused: false) }
                if let stop = stopCapture { Button("停止采集") { model.revoke(paused: false); stop() } }
                Spacer()
                Button("关闭") { model.revoke(paused: false); dismiss() }
            }
        }
        .padding(24).frame(width: 510)
        .onDisappear { model.revoke(paused: false) }
    }
}

@MainActor private struct ReviewSteps: View {
    let model: HomeProposal
    @ObservedObject var item: ProposalReview
    @State private var cooling = false
    @State private var remaining = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.goal).font(.headline)
            if model.follows {
                Text(model.replaced ? "色块已换边，请重新核对位置并确认。" : "首次确认前允许自动更新一次位置，仍需逐步确认。").foregroundStyle(.orange)
            } else if model.live {
                Text("专用合成窗口 · 仅将色块左右位置映射到模拟画板，换色或检测到丢帧即撤销。").font(.caption)
            }
            ForEach(model.steps.indices, id: \.self) { i in
                Label(model.steps[i], systemImage: i < item.receipts.count ? "checkmark.circle.fill" :
                        i == item.receipts.count ? "arrow.right.circle" : "circle")
            }
            Divider()
            switch item.phase {
            case .review:
                if let token = item.token {
                    HStack {
                        Button("确认第 \(item.receipts.count + 1) 步并模拟") { model.approve(token) }
                            .buttonStyle(.borderedProminent).disabled(cooling || model.cooling)
                        Text("剩余 \(remaining) 秒").monospacedDigit()
                    }
                }
            case .pending, .ready: Text("正在核验本步结果…")
            case .complete: Text("已核验 \(item.receipts.count)/\(model.steps.count) 步，模拟按键已释放。").foregroundStyle(.green)
            case .failed: Text("步骤验证失败，已中止。请关闭并重新规划。").foregroundStyle(.red)
            default:
                Text(model.interruption ?? (model.remaining(item) <= 0 ? "审核已超时" : "计划已撤销")).foregroundStyle(.orange)
                if model.live {
                    Button("放弃旧计划，重新取帧") { model.revoke(paused: true) }
                }
            }
            if [.review, .pending, .ready].contains(item.phase) {
                Button("暂停") { model.revoke(paused: true) }
            }
        }
        .onReceive(Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()) { _ in
            item.refresh()
            cooling = model.cooling
            remaining = Int(ceil(model.remaining(item)))
        }
    }
}
