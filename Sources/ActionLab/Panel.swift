import SwiftUI

@MainActor struct ActionPanel: View {
    @ObservedObject var lab: Lab

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("动作实验室").font(.title.bold())
                Spacer()
                if lab.stopped {
                    Button("解除急停") { lab.reset() }.disabled(lab.running)
                }
                Button("急停 Esc") { lab.cancel(emergency: true) }
                    .keyboardShortcut(.escape, modifiers: [])
                    .buttonStyle(.borderedProminent).tint(.red)
            }
            Text("系统执行 idle · 仅模拟 · SkyAgentActionLab · 当前画板 320 × 160 · 不操作其他应用")
            HStack(spacing: 18) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(.indigo.opacity(0.10))
                    if lab.board.marks > 0 {
                        Circle().fill(.indigo).frame(width: 14, height: 14)
                            .position(x: CGFloat(lab.board.x), y: CGFloat(lab.board.y))
                    }
                }.frame(width: 320, height: 160)
                VStack(alignment: .leading, spacing: 10) {
                    Text(lab.stopped ? "已急停" : lab.running ? "模拟执行中" : "待命").font(.headline)
                    Text("标记次数  \(lab.board.marks)")
                    Text("按键完成  \(lab.board.taps)")
                    Text(lab.board.held == nil ? "按键已释放" : "空格按住中")
                }
            }
            HStack {
                Button("计划标记") { lab.propose(.point(x: 210, y: 80)) }
                Button("计划按住空格") { lab.propose(.hold(.space, milliseconds: 1500)) }
                Button("计划清空画板") { lab.propose(.clearBoard) }
            }.disabled(lab.running || lab.stopped)
            Text(lab.plan?.action.label ?? "请选择模拟计划").font(.headline)
            Text("有效期 10 秒 · 最多每秒 2 次 · 高风险确认仅对当前计划有效").foregroundStyle(.secondary)
            HStack {
                if let plan = lab.plan, plan.action.highRisk {
                    Button(lab.consent == plan.id ? "已确认清空" : "确认清空此画板") { lab.confirm(plan.id) }
                        .disabled(lab.consent == plan.id)
                }
                Spacer()
                Button("取消") { lab.cancel(emergency: false) }
                Button("执行模拟") { lab.execute() }.buttonStyle(.borderedProminent)
                    .disabled(lab.plan == nil || (lab.plan?.action.highRisk == true && lab.consent != lab.plan?.id))
            }
            Divider()
            Text("最近审计 · 内存中最多 32 条").font(.caption)
            if let event = lab.audit.last {
                Text("\(event.kind.rawValue) · \(event.failure?.rawValue ?? "验证通过") · \(event.elapsedMS) ms")
            } else { Text("暂无记录") }
        }
        .padding(24).frame(width: 570)
        .onDisappear { lab.cancel(emergency: true) }
    }
}

@MainActor public struct SimulationPanel: View {
    @StateObject private var lab = Lab(executor: MockExecutor())
    @Environment(\.scenePhase) private var phase
    public init() {}
    public var body: some View {
        ActionPanel(lab: lab)
            .onChange(of: phase) { if $0 != .active { lab.cancel(emergency: true) } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                lab.cancel(emergency: true)
            }
    }
}
