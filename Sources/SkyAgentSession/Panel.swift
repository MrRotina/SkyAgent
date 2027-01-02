import SwiftUI
import SkyAgentModels

public struct TaskHome {
    struct Request: Identifiable {
        let id = UUID()
        let text: String
        var allowsLayoutAdvice = false
        var draft: String?
        var readOnly = false
        var instruction: WindowInstruction?
        var ollama: OllamaWindow?
        var stepImage: WorkbenchImage?
        var visual: Bool { text == "visual" || text.hasPrefix("visual ") }
    }

    // User-authored text only, bounded to this Home instance. Never persist
    // observations, provider credentials, requests, approvals or execution state.
    struct RecentDraft: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }
    private(set) var recentDrafts: [RecentDraft] = []

    private mutating func remember(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 4096 else { return }
        recentDrafts.removeAll { $0.text == text }
        recentDrafts.insert(RecentDraft(text: text), at: 0)
        if recentDrafts.count > 5 { recentDrafts.removeLast(recentDrafts.count - 5) }
    }

    mutating func restoreDraft(_ id: UUID) {
        guard request == nil, input.isEmpty,
              let item = recentDrafts.first(where: { $0.id == id }) else { return }
        input = item.text
        interpretationError = nil
        offerAdvisor = false
    }

    mutating func clearDrafts() { recentDrafts.removeAll() }

    public var diagnostics = false
    var offerAdvisor = false
    var input = ""
    var request: Request?
    var interpretationError: String?

    public init() {}

    public mutating func suggestWorkspaceGoal() {
        if input.isEmpty { input = "先搜索 A，再筛选，最后查看详情" }
    }

    var canSubmit: Bool {
        request == nil && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func submit() {
        guard canSubmit else { return }
        // Forward the exact input to the existing strict parser.
        request = Request(text: input, allowsLayoutAdvice: offerAdvisor && !WindowQuery.handles(input) && WorkspaceProgram.handles(input), draft: input)
        remember(input)
        offerAdvisor = false
        input = ""
    }

    @MainActor mutating func plan(using resolve: WindowInstruction.Resolver?, workbench: Bool) {
        guard canSubmit else { return }
        interpretationError = nil
        guard let resolve = resolve, !WindowQuery.handles(input), !workbench || WorkspaceProgram(input) == nil,
              input != "visual", !input.hasPrefix("visual ") else { submit(); return }
        do {
            let result = try resolve(input)
            request = Request(text: result.canonical, draft: input, instruction: result)
            remember(input)
            offerAdvisor = false
            input = ""
        } catch {
            interpretationError = (error as? WindowInstruction.Failure ?? .unsupported).hint
        }
    }

    @MainActor mutating func selectedWindow(using resolve: WindowInstruction.Resolver?, readOnly: Bool) {
        guard canSubmit else { return }
        do {
            guard let resolve = resolve else { throw WindowInstruction.Failure.stale }
            let instruction = try resolve(input)
            request = Request(text: instruction.canonical, draft: input, readOnly: readOnly, instruction: instruction)
            remember(input)
            interpretationError = nil
            offerAdvisor = false
            input = ""
        } catch {
            interpretationError = (error as? WindowInstruction.Failure ?? .unsupported).hint
        }
    }

    mutating func edit(_ id: UUID) {
        guard let item = request, item.id == id, let draft = item.draft else { return }
        request = nil
        input = draft
        interpretationError = nil
        offerAdvisor = false
    }

    @MainActor mutating func planLocally(model: String, image: WorkbenchImage?,
                                          resolve: WindowInstruction.Resolver?,
                                          transport: OllamaTransport = OllamaLoopback()) {
        guard canSubmit else { return }
        guard let image = image, OllamaWindow.validTag(model) else {
            interpretationError = "需要当前合成工作台和完整的本机模型名及标签。"
            return
        }
        let original = input
        plan(using: resolve, workbench: true)
        guard var item = request else { return }
        guard WindowQuery(item.text) != nil,
              let planner = OllamaWindow(model: model, task: item.id, transport: transport, image: image) else {
            request = nil
            input = original
            interpretationError = "本地视觉规划只接受工作台文字定位任务，请使用“按当前画面理解”。"
            return
        }
        item.ollama = planner
        item.allowsLayoutAdvice = false
        request = item
    }

    @MainActor mutating func planFlash(image: WorkbenchImage?, resolve: WindowInstruction.Resolver?) {
        guard canSubmit, let image = image else { return }
        let original = input
        plan(using: resolve, workbench: true)
        guard var item = request else { return }
        guard WindowQuery(item.text) != nil else {
            request = nil
            input = original
            interpretationError = "逐帧审核需要合成工作台文字定位任务。"
            return
        }
        item.allowsLayoutAdvice = false
        item.stepImage = image
        request = item
    }

    mutating func openArchive() {
        guard request == nil else { return }
        request = Request(text: "")
    }
}

@MainActor public struct TaskComposer: View {
    @State private var modelName = ""
    @State private var reviewingBoard = false
    @Binding private var home: TaskHome
    let workbenchActive: Bool
    let workspace: WorkspaceFeed
    let windowFeed: WindowQuery.Feed?
    let resolver: WindowInstruction.Resolver?
    let stepProvider: ModelProvider
    let workbenchImage: WorkbenchImage?
    let marker: MarkerSource
    let feed: SyntheticFeed
    let claim: @MainActor () -> SyntheticFeed?
    let stopCapture: (@MainActor () -> Void)?

    public init(home: Binding<TaskHome>, workbenchActive: Bool = false, workspace: @escaping WorkspaceFeed, windowFeed: WindowQuery.Feed? = nil, resolver: WindowInstruction.Resolver? = nil, stepProvider: ModelProvider = LocalWindowStepProvider(), workbenchImage: WorkbenchImage? = nil, marker: @escaping MarkerSource, feed: @escaping SyntheticFeed,
                claim: @escaping @MainActor () -> SyntheticFeed?,
                stopCapture: (@MainActor () -> Void)?) {
        self._home = home
        self.workbenchActive = workbenchActive
        self.workspace = workspace
        self.windowFeed = windowFeed
        self.resolver = resolver
        self.stepProvider = stepProvider
        self.workbenchImage = workbenchImage
        self.marker = marker
        self.feed = feed
        self.claim = claim
        self.stopCapture = stopCapture
    }

    private var selectedWindow: Bool { windowFeed != nil && !workbenchActive }
    private func suggest() {
        if selectedWindow { home.selectedWindow(using: resolver, readOnly: true) }
        else { home.plan(using: resolver, workbench: workbenchActive) }
    }

    private var localModelOptions: some View {
        DisclosureGroup("可选模型审核 · 仅合成工作台") {
            #if canImport(SkyAgentFlashKit)
            Button("DeepSeek · 逐帧预览后单独授权") {
                home.planFlash(image: workbenchImage, resolve: resolver)
            }.disabled(!home.canSubmit)
            Divider()
            #endif
            Text("本机 Ollama 只用已驻留模型。请确认本机服务已禁用云端。读取观察后，每步把过滤后的合成工作台图发到本机，最多 12 次，仍需逐步确认。")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("模型名:标签", text: $modelName)
                Button("仅本任务使用 Ollama") {
                    home.planLocally(model: modelName, image: workbenchImage, resolve: resolver)
                    if home.request != nil { modelName = "" }
                }.disabled(!home.canSubmit || !OllamaWindow.validTag(modelName))
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(workbenchActive ? "工作台任务" : windowFeed != nil ? "窗口任务 · 本地只读" : "离线任务", systemImage: "checklist").font(.title3.bold())
                #if canImport(SkyAgentFlashKit)
                if workbenchActive && !WindowQuery.handles(home.input) {
                    Picker("建议", selection: $home.offerAdvisor) {
                        Text("仅本地").tag(false)
                        Text("可选 DeepSeek 核对").tag(true)
                    }.fixedSize()
                }
                #endif
                Spacer()
                if home.diagnostics { Button("合成窗口四步模拟") { reviewingBoard = true } }
                Menu("视觉示例") {
                    if workbenchActive && resolver != nil {
                        Button("按当前画面理解") { home.input = "请先在 SEARCH 输入 B 并选中，然后到 FILTER 向下翻三行，最后查看 DETAILS" }
                    }
                    if windowFeed != nil {
                        Button("按窗口文字定位") { home.input = "点击「SEARCH」；点击「FILTER」滚动2行" }
                    }
                    Button("搜索、筛选并查看详情") { home.input = "先搜索 B，再筛选，最后查看详情并滚动 3 行" }
                    Button("等待画面变化") { home.input = "当详情在搜索左侧时查看详情，然后当筛选可见时筛选" }
                    Button("按画面位置选择") { home.input = "从左到右点击搜索、筛选、详情" }
                    Button("色块画板") { home.input = "visual blue 3 B" }
                }
                    .disabled(!home.input.isEmpty)
                if !home.recentDrafts.isEmpty {
                    Menu("最近草稿") {
                        Text("仅本次运行保留；恢复后需重新生成和确认。")
                        ForEach(home.recentDrafts) { draft in
                            Button(String(draft.text.prefix(36))) { home.restoreDraft(draft.id) }
                                .disabled(home.request != nil || !home.input.isEmpty)
                        }
                        Divider()
                        Button("清除最近草稿", role: .destructive) { home.clearDrafts() }
                    }
                }
                Button("任务与存档") { home.openArchive() }
            }
            HStack {
                TextField(windowFeed != nil && !workbenchActive ? "请在列表向下翻三行，最后查看详情" : "搜索 A，然后筛选，最后查看详情", text: $home.input)
                    .accessibilityLabel("离线任务指令")
                    .onSubmit { suggest() }
                if selectedWindow {
                    Button("仅模拟") { home.selectedWindow(using: resolver, readOnly: false) }
                        .disabled(!home.canSubmit)
                }
                Button(selectedWindow ? "只读建议" : "生成计划") { suggest() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!home.canSubmit)
            }.controlSize(.large)
            if workbenchActive && workbenchImage != nil && !home.offerAdvisor {
                localModelOptions
            }
            if let issue = home.interpretationError {
                Text(issue).font(.callout).foregroundStyle(.orange)
            }
            Text(selectedWindow ? "只读建议仅显示目标和位置，不执行动作。仅模拟只改变内存画板。两者均不上传。"
                 : WindowQuery.handles(home.input)
                 ? "默认本地定位，仅模拟。只有合成工作台可另选模型，云审核逐帧授权。"
                 : workbenchActive && home.offerAdvisor
                 ? "仍由本地规划。核对仅限合成布局，每次发送需另行确认，不发送原图。"
                 : "仅使用合成样本和模拟画板。生成计划后需确认，再逐步执行。")
                .font(.callout).foregroundStyle(.secondary)
            let readiness = HomeControlReadiness.current
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(readiness.title, systemImage: "lock")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(readiness.detail)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if home.diagnostics {
                Text(readiness.diagnostic).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onChange(of: home.input) { _ in home.interpretationError = nil }
        .onChange(of: workbenchActive) { _ in home.offerAdvisor = false; modelName = "" }
        .sheet(isPresented: $reviewingBoard) {
            BoardReviewPanel(feed: feed, stopCapture: stopCapture)
        }
        .sheet(item: $home.request) { item in
            if item.readOnly {
                if let instruction = item.instruction {
                    ReadOnlyWindowPanel(instruction: instruction, feed: windowFeed, stopCapture: stopCapture, edit: { home.edit(item.id) })
                        .id(item.id)
                }
            } else if WindowQuery.handles(item.text) || WorkspaceProgram.handles(item.text) {
                WorkspacePanel(taskID: item.id, goal: item.text, feed: workspace, windowFeed: item.instruction?.bind(windowFeed) ?? windowFeed, stepProvider: item.ollama ?? stepProvider, stepImage: item.stepImage, stopCapture: stopCapture,
                               allowsLayoutAdvice: workbenchActive && item.allowsLayoutAdvice, edit: item.draft == nil ? nil : { home.edit(item.id) })
            } else if item.visual {
                HomeProposalPanel(goal: item.text, marker: marker, stopCapture: stopCapture)
            } else {
                TaskPanel(feed: feed, claim: claim, initial: item.text,
                          diagnostics: home.diagnostics, stopCapture: stopCapture)
            }
        }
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
    let feed: SyntheticFeed
    let claim: @MainActor () -> SyntheticFeed?
    let initial: String
    let diagnostics: Bool
    let stopCapture: (@MainActor () -> Void)?
    @State private var opened = false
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
                if let stop = stopCapture {
                    Button("停止采集") { stop() }
                }
                Button("停止任务") { session.stop() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(session.phase == .stopped)
            }
            Text(session.modelStatus + " · 仅本地模拟")
                .foregroundStyle(.secondary)
            if diagnostics {
                HStack {
                    Button("检查样本") { session.plan(.inspect) }
                    Button("比较样本") { session.plan(.compare) }
                    Button("窗口标记") { invalid = false; session.windowMark(feed) }.help("仅限专用合成采集，先启用本地 OCR 和上半屏遮罩")
                    Button("长任务 · 21 步") { session.plan(.compare, rounds: 10) }
                    Spacer()
                    Button(session.connected ? "模拟断线" : "模拟重连") {
                        session.connectivity(!session.connected)
                    }
                }.disabled(session.phase == .stopped)
            }
            HStack {
                TextField("检查 2 / 比较 3 / 标记中心", text: $input)
                    .onSubmit { submit() }
                Button("生成计划") { submit() }
                if !diagnostics && !session.connected {
                    Button("模拟重连") { session.connectivity(true) }
                }
                Button("重新审核") { session.reviewAgain() }.disabled(!session.canReviewAgain)
            }.disabled(session.phase == .stopped)
            if diagnostics, let state = session.stateMS, let drain = session.drainMS {
                Text(String(format: "停止至视图更新 %.2f ms · 步骤释放 %.2f ms", state, drain)).font(.caption)
            } else if session.isWindowTask && session.phase == .failed {
                Text("需专用合成窗口和有效变化。启用本地 OCR、遮住上半屏后重审。").font(.caption)
            } else if invalid {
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
                if diagnostics {
                    HStack {
                        Text("快捷指令").foregroundStyle(.secondary)
                        Button("采用已验证云结果") {
                            invalid = false
                            guard let match = claim() else {
                                notice = "没有可用的专用窗口验证结果。未发送请求。"
                                return
                            }
                            notice = "已使用一次红蓝匹配结果，仅供本地模拟。"
                            session.windowMark(match, matched: true)
                        }.disabled(session.phase != .idle || session.draining).help("仅使用已有专用窗口红蓝匹配结果，不联网")
                        Button("改为比较") { session.simulatedSpeech("改为比较") }
                        Button("停止") { session.simulatedSpeech("停止") }
                    }.disabled(session.phase == .stopped)
                }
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
        .onAppear {
            guard !opened else { return }
            opened = true
            if !initial.isEmpty { invalid = !session.submit(initial) }
        }
        .task(id: session.planID) {
            guard session.isWindowTask else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
                guard !Task.isCancelled, session.isWindowTask,
                      ![.idle, .stopped, .complete, .failed, .timedOut].contains(session.phase) else { return }
                session.pollWindow()
            }
        }
        .onChange(of: session.phase) { _ in session.stoppedViewUpdated() }
        .onDisappear { session.clear() }
    }

    private func submit() {
        invalid = !session.submit(input)
        input = ""
    }

    private var canPause: Bool { session.phase == .pending || session.phase == .ready }
}
