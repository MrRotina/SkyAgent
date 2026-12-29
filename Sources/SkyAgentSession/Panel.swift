import SwiftUI

@MainActor public struct OfflineTaskButton: View {
    @State private var visible = false
    public init() {}
    public var body: some View {
        Button("离线任务") { visible = true }
            .sheet(isPresented: $visible) { TaskPanel() }
    }
}

private extension Step {
    var name: String {
        switch self {
        case .sample: return "读取合成样本"
        case .classify: return "模拟分类"
        case .compare: return "模拟比较"
        case .summarize: return "生成模拟摘要"
        }
    }
}

private extension Session.Phase {
    var name: String {
        switch self {
        case .idle: return "未选择任务"
        case .review: return "等待确认"
        case .ready: return "可以执行下一步"
        case .pending: return "模拟执行中"
        case .paused: return "已暂停"
        case .disconnected: return "模拟断线"
        case .timedOut: return "已超时，请重新选定计划"
        case .failed: return "验证失败，请重新选定计划"
        case .complete: return "任务完成"
        case .stopped: return "已停止，清空后可重新开始"
        }
    }
}

@MainActor private struct TaskPanel: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = Session(provider: OfflineProvider(delayNS: 1_500_000_000))

    var body: some View {
        let planID = session.planID
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("离线任务").font(.title.bold())
                Spacer()
                Button("停止任务") { session.stop() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(session.phase == .stopped)
            }
            Text("仅使用合成数据和模拟语音指令，不录音、不联网、不控制应用。")
                .foregroundStyle(.secondary)
            HStack {
                Button("检查样本") { session.plan(.inspect) }
                Button("比较样本") { session.plan(.compare) }
                Button("长任务 · 21 步") { session.plan(.compare, rounds: 10) }
                Spacer()
                Button(session.connected ? "模拟断线" : "模拟重连") {
                    session.connectivity(!session.connected)
                }
            }.disabled(session.phase == .stopped)
            Text("切换计划会取消当前步骤、清空旧记录，并要求重新确认。").font(.caption)
            Divider()
            HStack {
                Text(session.phase.name).font(.headline)
                if session.draining { Text("等待旧请求退出").font(.caption) }
                Spacer()
                Text("已验证 \(session.evidence.count) / \(session.steps.count)").monospacedDigit()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if session.steps.isEmpty { Text("选择一个任务查看步骤。").foregroundStyle(.secondary) }
                    ForEach(Array(session.steps.enumerated()), id: \.offset) { i, step in
                        HStack {
                            Text("\(i + 1). \(step.name)")
                            Spacer()
                            if i < session.evidence.count {
                                Label("模拟回执已验证", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else if i == session.pending?.index {
                                Text("执行中").foregroundStyle(.blue)
                            } else { Text("未执行").foregroundStyle(.secondary) }
                        }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 150).background(.quaternary, in: RoundedRectangle(cornerRadius: 8)).id(planID)
            Group {
                HStack {
                    Button("确认计划") { session.confirm(planID) }
                        .disabled(session.phase != .review || session.draining)
                    Button("执行下一步") { _ = session.next() }
                        .buttonStyle(.borderedProminent).disabled(session.phase != .ready || session.draining)
                    Button("暂停") { session.pause() }.disabled(!canPause)
                    Button("恢复") { session.resume() }.disabled(session.phase != .paused || session.draining)
                }
                HStack {
                    Text("模拟语音").foregroundStyle(.secondary)
                    Button("说“暂停”") { session.simulatedSpeech("暂停") }.disabled(!canPause)
                    Button("说“改为比较”") { session.simulatedSpeech("改为比较") }
                    Button("说“停止”") { session.simulatedSpeech("停止") }
                }.disabled(session.phase == .stopped)
                Divider()
                HStack {
                    Button("清空任务") { session.clear() }
                    Spacer()
                    Button("关闭并清空") { session.clear(); dismiss() }
                }
            }
        }
        .padding(22).frame(width: 570)
        .onDisappear { session.clear() }
    }

    private var canPause: Bool { session.phase == .pending || session.phase == .ready }
}
