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
        case .mark: return "在内存画板中心 (160, 80) 标记一次"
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
        case .planning: return "正在核对计划"
        case .idle: return "未选择任务"
        case .review: return "等待确认"
        case .ready: return "可以执行下一步"
        case .pending: return "模拟执行中"
        case .paused: return "已暂停"
        case .disconnected: return "模拟断线"
        case .timedOut: return "已超时，请重新审核"
        case .failed: return "验证失败或步骤过期，请重新审核"
        case .complete: return "任务完成"
        case .stopped: return "已停止，清空后可重新开始"
        }
    }
}

@MainActor private struct TaskPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var invalid = false
    @State private var notice = "仅手动保存，覆盖上次存档。恢复需重新确认。"
    private let store = CheckpointStore.local
    @StateObject private var session = Session(provider: OfflineProvider(delayNS: 1_500_000_000))

    var body: some View {
        let planID = session.planID
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("离线任务").font(.title.bold())
                Spacer()
                Button("停止任务") { session.stop() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(session.phase == .stopped)
            }
            Text(session.modelStatus + " · 不联网、不控制应用。切换计划清空进度。")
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
            HStack {
                TextField("检查 2 / 比较 3 / 标记中心", text: $input)
                    .onSubmit { submit() }
                Button("生成计划") { submit() }
                Button("重新审核") { session.reviewAgain() }.disabled(!session.canReviewAgain)
            }.disabled(session.phase == .stopped)
            if invalid {
                Text("仅支持检查或比较（可加 1–10 轮）及标记中心，原任务未变。").foregroundStyle(.orange).font(.caption)
            } else if session.goal == .mark {
                Text("仅模拟，不可保存。采样后请在 10 秒内完成标记，过期需重新审核。").font(.caption)
            }
            Divider()
            HStack {
                Text(session.phase.name).font(.headline)
                if session.draining { Text("等待旧请求退出").font(.caption) }
                Spacer()
                Text("进度 \(session.completed) / \(session.steps.count)").monospacedDigit()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if session.steps.isEmpty { Text("选择一个任务查看步骤。").foregroundStyle(.secondary) }
                    ForEach(Array(session.steps.enumerated()), id: \.offset) { i, step in
                        HStack {
                            Text("\(i + 1). \(step.name)")
                            Spacer()
                            if i < session.restored {
                                Text("来自存档").foregroundStyle(.secondary)
                            } else if let result = session.result(at: i) {
                                Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else if i == session.pending?.index {
                                Text("执行中").foregroundStyle(.blue)
                            } else { Text("未执行").foregroundStyle(.secondary) }
                        }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 150).background(.quaternary, in: RoundedRectangle(cornerRadius: 8)).id(planID)
            if let message = session.feedback { Text(message).font(.callout.bold()) }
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
                    Text("快捷指令").foregroundStyle(.secondary)
                    Button("暂停任务") { session.simulatedSpeech("暂停") }.disabled(!canPause)
                    Button("改为比较") { session.simulatedSpeech("改为比较") }
                    Button("停止") { session.simulatedSpeech("停止") }
                }.disabled(session.phase == .stopped)
                Divider()
                HStack {
                    Button("暂停并保存") {
                        do {
                            try session.save(to: store)
                            notice = "已保存进度 \(session.completed)/\(session.steps.count)。后续进度需再次保存。"
                        } catch { notice = "保存失败，未确认写入。请检查本地存储。" }
                    }.disabled(!session.canSave)
                    Button("恢复存档") {
                        do {
                            notice = try session.restore(from: store) ? "已读取。请核对步骤，断线时先模拟重连。" : "没有本地存档。"
                        } catch { notice = "存档无效或无法读取，未恢复。" }
                    }.disabled(session.phase != .idle || session.draining)
                    Button("删除存档") {
                        do { try store.erase(); notice = "本地存档已清除。" }
                        catch { notice = "删除失败，存档可能仍存在。" }
                    }
                }
                Text(notice).font(.caption)
                HStack {
                    Button("清空当前任务") { input = ""; invalid = false; session.clear() }
                    Text("清空或关闭保留手动存档").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("关闭") { session.clear(); dismiss() }
                }
            }
        }
        .padding(22).frame(width: 570)
        .onDisappear { session.clear() }
    }

    private func submit() {
        invalid = !session.submit(input)
        input = ""
    }

    private var canPause: Bool { session.phase == .pending || session.phase == .ready }
}
