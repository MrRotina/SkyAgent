#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation
import Combine
import CoreGraphics
#if canImport(SkyAgentFlashKit)
import SkyAgentFlashKit
#endif
import SkyAgentModels

/// Local review owns one disposable memory board. A receipt requires both
/// its verified board revision and a newer observation of the approved label.
@MainActor final class WorkspaceReview: ObservableObject {
    enum Phase { case idle, locating, planning, review, pending, checking, paused, failed, stopped, complete }
    typealias Planner = (WorkspaceGoal, WorkspaceReading) -> WorkspacePlan?
    @Published private(set) var phase = Phase.idle
    @Published private(set) var continuityNote = ""
    @Published private(set) var message = ""
    @Published private(set) var steps = [String]()
    @Published private(set) var verified = 0
    @Published private(set) var token: UUID?
    @Published private(set) var cooling = false
    private(set) var replacements = 0
    private let feed: WorkspaceFeed
    private let query: WindowQuery?
    let namedWindow: Bool
    @Published private var program: WorkspaceProgram?
    private let provider: LayoutProvider
    let planning: WindowPlanningSession
    let stepImage: WorkbenchImage?
    struct FrozenStep {
        let offer: WindowStepOffer
        let image: CGImage
    }
    @Published private(set) var flashApproval: UUID?
    @Published private(set) var frozen: FrozenStep?
    private var generation = UUID()
    var deciding: Bool { stepTicket != nil }
    var planningSummary: String {
        if stepImage != nil {
            return "DeepSeek · " + (deciding ? "本帧请求中" : "不会自动发送") + " · 工作台剩余 " + String(slots) + "/4 次"
        }
        let label = planning.modelName.map { "Ollama · " + $0 } ?? (planning.location == .mock ? "模拟" : planning.location == .local ? "本地" : "不可用")
        return "\(label)规划 · 本任务已申请 \(stepRequests)/\(planning.limit) 次 · 禁用云端"
    }
    private var stepJob: Task<Void, Never>?
    private var stepTicket: UUID?
    private var stepStarted = 0.0
    private var waitAfter: Int?
    private var waitCount = 0
    private var verifiedSteps = [WindowStepOffer.Verified]()
    @Published private(set) var stepRequests = 0
    @Published private(set) var receipts = [WorkspaceReceipt]()
    @Published private(set) var feedback = ""
    @Published private(set) var canRecover = false
    struct Anchor: Identifiable {
        let id: String
        let box: CGRect
    }
    struct Evidence: Identifiable {
        let id: UInt64
        let action: String
        let frame: Int
        let summary: String
    }
    @Published private(set) var evidence = [Evidence]()
    @Published private(set) var anchors = [Anchor]()
    var focus: String? { goal?.label.title }
    var location: String? {
        guard namedWindow, let reading = last, let goal = goal,
              let box = reading.target(goal.label), let window = reading.window else { return nil }
        return "窗口 #\(window.number) · 目标中心距左 \(Int(box.midX * 100))%、距上 \(Int(box.midY * 100))% · 画板 320×160"
    }
    var observationNumber: Int? { last?.sequence }
    private struct Suspended {
        let receipt: BoardTask.Receipt
        let observation: WorkspaceReading
        let step: BoardTask.ReviewedStep
    }
    private var suspended: Suspended?
    var canPause: Bool {
        active && (!committed || (phase == .review && token != nil && verified > 0 && !advised &&
            dispatch == nil && released && !draining && !requiresReconciliation))
    }
    private var goal: WorkspaceGoal? {
        guard let program = program, program.goals.indices.contains(receipts.count) else { return nil }
        return program.goals[receipts.count]
    }
    var itinerary: [String] {
        guard let query = query else { return program?.itinerary ?? [] }
        return (program ?? query.program).goals.map { query.title($0.label) + " · " + $0.summary }
    }
    private var condition: WorkspaceProgram.Condition? { program?.condition(at: receipts.count) }
    private var locatingMessage: String {
        guard let condition = condition else { return "等待下一帧确认目标位置…" }
        return "等待连续两帧满足“" + condition.title + "”，最多 8 秒。仍需逐步确认。"
    }
    var total: Int { program?.actionCount ?? 0 }
    var completed: Int { evidence.count }
    private var pendingRequest: LayoutRequest?
    private var worker: Task<WorkspacePlan?, Never>?
    @Published private(set) var layoutBusy = false
    private var adviceJob: Task<Void, Never>?
    @Published private(set) var advising = false
    @Published private(set) var advised = false
    @Published private(set) var adviceCount = 0
    @Published private(set) var adviceTokens = 0
    @Published private(set) var estimate = 0.0
    private var attemptedIndex: Int?
    var slots: Int { AdviceAllowance.shared.remaining }
    var canAsk: Bool {
        !namedWindow && phase == .review && !committed && !cooling && !advised && !advising &&
            attemptedIndex != receipts.count && slots > 0 && token != nil && attempts < 8
    }
    private var requestedAt = 0.0
    private var attempts = 0
    var spatial: Bool { program?.byPosition == true }
    private var pinnedWindow: WorkspaceReading.Window?
    private var pinned: UUID?
    private var deadline: TimeInterval?
    private var recovered = false
    private var gapRecoveryUsed = false
    private var locatingSince = 0.0
    @Published private(set) var requiresReconciliation = false
    @Published private(set) var recoveryNote = ""
    private var recoverySequence = 0
    private var relocations = 0
    private let planner: Planner
    private let clock: () -> TimeInterval
    private let date: () -> Date
    private var board: BoardTask?
    private var plan: WorkspacePlan?
    private var last: WorkspaceReading?
    private var started = 0.0
    private var lastArrival = 0.0
    private var next = 0.0
    // Route selected by the host, never by task text or provider output.
    // PR 30 is restricted to a different signed fixture. No fallback or post API.
    enum ExecutionRoute { case memory, system }
    private let route: ExecutionRoute
    private let allowedTools: Set<ReviewedTool>
    private var available: Set<ReviewedTool> {
        let backend = route == .memory ? ReviewedTool.memory : ReviewedTool.workspaceSystem
        return allowedTools.intersection(backend).intersection(provider.capabilities)
    }

    private func missing(_ program: WorkspaceProgram) -> [ReviewedTool] {
        let needed = Set(program.goals.dropFirst(receipts.count).flatMap { $0.tools })
        let absent = needed.subtracting(available)
        return ReviewedTool.allCases.filter { absent.contains($0) }
    }

    private func requireTools(_ program: WorkspaceProgram) -> Bool {
        let absent = missing(program)
        guard !absent.isEmpty else { return true }
        message = "缺少" + absent.map { $0.name }.joined(separator: "、") + "能力。请修改剩余任务，未自动执行或省略步骤。"
        return false
    }

    var toolSummary: String {
        guard let program = program else { return "" }
        let tools = Set(program.goals.dropFirst(receipts.count).flatMap { $0.tools })
        guard !tools.isEmpty, !requiresReconciliation else { return "" }
        return (route == .memory ? "剩余模拟范围 · " : "系统投递已锁定 · ") +
            ReviewedTool.allCases.filter { tools.contains($0) }.map { $0.name }.joined(separator: "、")
    }

    var confirmationDetail: String {
        guard let plan = plan, let step = plan.reviewedStep(verified) else { return "" }
        switch step {
        case .click: return "核对当前目标位置，只标记一次。"
        case .scroll: return "仅改变画板偏移，下一步须等待新观察。"
        case .sample: return "仅输入上方样本，禁止粘贴或提交。"
        case .shiftRight: return "短按后释放组合键，核验释放后才能继续。"
        }
    }
    private struct Dispatch {
        let window: WorkspaceReading.Window?
        let step: BoardTask.ReviewedStep
        let position: CGRect
        let observed: Date
        let execution: ReviewedDispatch
    }
    private var dispatch: Dispatch?
    private var committed = false
    var released: Bool { board?.released ?? true }
    var draining: Bool { board?.draining ?? false }
    var active: Bool { [.locating, .planning, .review, .pending, .checking].contains(phase) }

    init(_ text: String, feed: @escaping WorkspaceFeed, windowFeed: WindowQuery.Feed? = nil, planner: @escaping Planner = WorkspacePlan.local,
         provider: LayoutProvider = LocalLayoutProvider(), stepProvider: ModelProvider = LocalWindowStepProvider(),
         stepImage: WorkbenchImage? = nil, taskID: UUID = UUID(), stepBudget: Int = 12, route: ExecutionRoute = .memory,
         allowedTools: Set<ReviewedTool> = ReviewedTool.memory,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         date: @escaping () -> Date = Date.init) {
        let named = WindowQuery.handles(text)
        let binding = named ? WindowQuery(text) : nil
        namedWindow = named
        query = binding
        let parsed = named ? binding?.program : WorkspaceProgram(text)
        program = parsed
        self.route = route
        self.allowedTools = allowedTools
        self.provider = provider
        self.stepImage = stepImage
        planning = WindowPlanningSession(task: taskID, provider: stepProvider, budget: stepBudget)
        if named {
            self.feed = {
                guard let binding = binding, let reading = windowFeed?(binding), reading.window != nil else { return nil }
                return reading
            }
        } else { self.feed = feed }
        self.planner = planner
        self.clock = clock
        self.date = date
        message = parsed == nil ? "指令无效，请使用“点击 搜索 输入 A”或“点击 详情 滚动 3”。" :
            "请确认已启动合成工作台。读取本地 OCR 后，每一步均需确认。"
        if named {
            if binding == nil { message = "格式示例：点击「项目」；点击右侧「列表」滚动2行。请使用完整标签。" }
            else if windowFeed == nil { message = "请先为指定窗口启动本地文字定位，或启动合成工作台。" }
            else { message = "仅在所选窗口本地匹配完整文字。确认后只在内存中模拟。" }
        }
    }

    var canBegin: Bool { goal != nil && (phase == .idle || phase == .paused || (phase == .failed && canRecover)) && !draining && released && !layoutBusy }

    var editable: Bool {
        !namedWindow && (phase == .paused || (phase == .failed && canRecover)) &&
            !committed && !requiresReconciliation && released && !draining && !layoutBusy
    }

    @discardableResult func amend(_ remaining: String) -> Bool {
        guard editable, let updated = WorkspaceProgram(preserving: receipts.map { $0.target }, remaining: remaining)
        else { message = "无法替换。请仅填写尚未完成的目标，最多四项、八步。"; return false }
        guard requireTools(updated) else { return false }
        program = updated
        steps = []
        token = nil
        message = "剩余目标已更新。请重新定位，完成的目标不会重做。"
        return true
    }

    func begin() {
        guard canBegin else { return }
        guard route == .memory else { end(.stopped, "当前工作台未启用系统控制。"); return }
        guard let requested = program else { return }
        guard requireTools(requested) else {
            if phase == .idle { phase = .paused }
            return
        }
        guard let first = feed(), first.sequence > 0, fresh(first) else {
            message = namedWindow ? "未取得当前窗口的新观察。请检查窗口定位开关、来源和识别区域。" : "尚无新鲜观察，请检查合成工作台和本地 OCR，稍后再读取。"
            return
        }
        guard pinned == nil || (pinned == first.source && pinnedWindow == first.window),
              clock() < (deadline ?? .infinity) else {
            end(.stopped, "来源已变或任务超时，请重新提交。"); return
        }
        if let checkpoint = suspended {
            let prior = checkpoint.observation
            guard phase == .paused, route == .memory, committed,
                  checkpoint.receipt == board?.lastReceipt, checkpoint.receipt.revision == UInt64(completed),
                  first.losses == prior.losses, first.sequence >= prior.sequence,
                  first.timestamp >= prior.timestamp, clock() - started < 10,
                  let plan = plan, plan.matches(first), stillFirst(first),
                  first.target(plan.goal.label) == prior.target(plan.goal.label) else {
                end(.stopped, "暂停期间目标、画板或时效变化，已保留已完成记录，不重放。")
                return
            }
            guard first.sequence > prior.sequence, first.timestamp > prior.timestamp else {
                message = "请等待暂停后的新观察，再恢复。"
                return
            }
            last = first
            anchors = labels(first)
            lastArrival = clock()
            locatingSince = lastArrival
            phase = .locating
            message = "等待第二帧复核原位置，仅恢复未完成步骤。"
            return
        }
        if phase == .failed {
            guard first.sequence > recoverySequence else { message = "请等待新观察后再恢复。"; return }
            recovered = true
        }
        canRecover = false
        if pinned == nil { pinned = first.source; pinnedWindow = first.window; deadline = clock() + 45 }
        continuityNote = ""
        record(first)
        last = first
        anchors = labels(first)
        board?.clear()
        plan = nil
        steps = []
        verified = 0
        token = nil
        started = clock()
        lastArrival = started
        locatingSince = started
        phase = .locating
        message = locatingMessage
    }

    private func fresh(_ frame: WorkspaceReading) -> Bool {
        (0...2).contains(date().timeIntervalSince(frame.timestamp))
    }

    private func record(_ frame: WorkspaceReading) {
        guard let c = frame.counters else { return }
        let note = "预览覆盖 \(c.overwritten) · 转换失败 \(c.conversions) · OCR #\(frame.sequence) · 替换 \(c.replaced) · 失败 \(c.failed)"
        if note != continuityNote { continuityNote = note }
    }

    private func discontinuity(_ frame: WorkspaceReading) -> String? {
        guard let previous = last, previous.source == frame.source,
              frame.window == pinnedWindow, frame.window == previous.window else { return "来源或窗口已变化" }
        let now = clock()
        guard now < (deadline ?? 0) else { return "任务总时限已到" }
        guard (0..<10).contains(now - started) else { return "当前目标审核超时" }
        guard (0...2).contains(now - lastArrival), fresh(frame) else { return "本地观察已过期" }
        if previous.losses != frame.losses {
            if let a = previous.counters, let b = frame.counters {
                if a.conversions != b.conversions { return "帧转换失败" }
                if a.failed != b.failed { return "OCR 处理失败" }
                if a.replaced != b.replaced { return "OCR 待处理帧被替换" }
            }
            return "观察计数不连续"
        }
        if previous.sequence == frame.sequence {
            return previous.timestamp == frame.timestamp ? nil : "同一观察的时间戳改变"
        }
        guard previous.sequence < Int.max, previous.sequence + 1 == frame.sequence else { return "OCR 序号跳变" }
        return frame.timestamp > previous.timestamp ? nil : "观察时间未递增"
    }

    private func continuous(_ frame: WorkspaceReading) -> Bool { discontinuity(frame) == nil }

    private func valid(_ suggestion: WorkspacePlan) -> Bool {
        guard active, plan == suggestion, available.isSuperset(of: suggestion.goal.tools), let frame = feed(), continuous(frame) else { return false }
        guard stillFirst(frame) else { return false }
        if let pending = dispatch, phase == .pending {
            guard route == .memory, pending.window == frame.window,
                  pending.execution.observation.generation == frame.source, pending.execution.observation.sequence <= frame.sequence,
                  frame.timestamp >= pending.observed, (0...1).contains(date().timeIntervalSince(pending.observed)),
                  pending.position == frame.target(suggestion.goal.label),
                  suggestion.reviewedStep(verified) == pending.step else { return false }
        }
        return suggestion.matches(frame)
    }

    private func stillFirst(_ reading: WorkspaceReading) -> Bool {
        guard let program = program, let ordered = program.ordered(from: receipts.count, in: reading)
        else { return false }
        return ordered.goals[receipts.count] == goal
    }

    private func labels(_ reading: WorkspaceReading) -> [Anchor] {
        let ids: [WorkspaceReading.Label] = query?.program.goals.map { $0.label } ?? [.search, .filter, .details]
        return ids.compactMap {
            guard let box = reading.target($0) else { return nil }
            return Anchor(id: $0.title, box: box)
        }
    }

    // Recovery is explicit, once, and only before any action on the current target.
    private func interrupt(_ reason: String) {
        let retry = !committed && !recovered && !draining && released && !requiresReconciliation &&
            dispatch == nil && attempts < 8 && clock() < (deadline ?? 0)
        recoverySequence = last?.sequence ?? 0
        end(.failed, retry ? reason + " 可重新定位当前目标，已完成目标不会重放。" : reason)
        canRecover = retry
    }

    private func end(_ state: Phase, _ reason: String) {
        if let flight = dispatch, flight.execution.needsReconciliation {
            requiresReconciliation = true
        }
        revokeStep()
        pendingRequest = nil
        suspended = nil
        dispatch?.execution.stop()
        dispatch = nil
        adviceJob?.cancel()
        adviceJob = nil
        advising = false
        advised = false
        // Synchronous providers may ignore cancellation. Retain the slot until
        // their actual exit; revocation below still takes effect immediately.
        worker?.cancel()
        canRecover = false
        anchors = []
        phase = state
        token = nil
        board?.stop()
        last = nil
        plan = nil
        message = reason
    }

    func stop() { end(.stopped, "已停止，旧确认已撤销。") }
    func pause() {
        guard active else { return }
        if committed {
            guard canPause, route == .memory, let frame = last, let plan = plan,
                  let board = board, let receipt = board.lastReceipt, let approval = token,
                  let nextStep = plan.reviewedStep(verified), valid(plan),
                  board.suspendAfterReceipt(approval, revision: UInt64(completed)) else {
                end(.stopped, "已有步骤提交，已停止。请核对结果，不会自动重放。")
                return
            }
            revokeStep()
            suspended = Suspended(receipt: receipt, observation: frame, step: nextStep)
            token = nil
            phase = .paused
            message = "已暂停并撤销确认。保留已核验步骤，原目标审核时限仍有效。"
        }
        else { end(.paused, "已暂停。恢复时重新读取目标并审核。") }
    }

    /// Replace the pending local approval. Only a fresh, operator-triggered
    /// request may use the advisor, never a timer, relocation or resume.
    func ask(_ advisor: WorkspaceAdvisor, approval: UUID, observation: Int, credential: String) {
        poll()
        guard canAsk, approval == token, let frame = last, frame.sequence == observation, let program = program,
              let plan = plan, let board = board, board.released, !board.draining,
              valid(plan), let newest = feed(), newest.sequence == frame.sequence,
              newest.timestamp == frame.timestamp, (1...512).contains(credential.utf8.count),
              credential.utf8.allSatisfy({ (33...126).contains($0) }) else {
            if phase == .review { message = "本次未发送。请核对最新观察、授权与凭证。" }
            return
        }
        let request = LayoutRequest(reading: frame, program: program, index: receipts.count, prior: receipts,
                                    capabilities: available.intersection(program.goals.dropFirst(receipts.count).flatMap { $0.tools }))
        guard let input = AdviceInput(request), AdviceAllowance.shared.reserve(input.ticket) else {
            message = "布局或预算校验未通过，本次未发送。仍可本地审核。"
            return
        }
        board.stop()
        token = nil
        attempts += 1
        attemptedIndex = request.index
        adviceCount += 1
        pendingRequest = request
        requestedAt = clock()
        advising = true
        phase = .planning
        message = "正在核对合成布局 #\(frame.sequence)，可随时停止。"
        adviceJob = Task { @MainActor [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.pendingRequest?.ticket == input.ticket,
                      self?.valid(plan) == true else { throw ModelError.cancelled }
                let result = try await advisor.propose(input, credential: credential)
                try Task.checkCancellation()
                self?.accept(result, request: request)
            } catch {
                guard let self = self, self.pendingRequest?.ticket == input.ticket else { return }
                let reason: String
                switch error as? ModelError {
                case .authentication, .missingCredential: reason = "凭证不可用"
                case .budget: reason = "超出估算预算"
                case .timeout: reason = "云端规划超时"
                case .rateLimited: reason = "请求受限"
                case .invalidResponse: reason = "动作建议未通过校验"
                default: reason = "未取得有效建议"
                }
                self.interrupt(reason + "，不会自动重试。")
            }
        }
    }

    private func accept(_ reply: AdviceResult, request: LayoutRequest) {
        guard advising, pendingRequest?.ticket == request.ticket else { return }
        poll()
        guard advising, pendingRequest?.ticket == request.ticket, phase == .planning else { return }
        guard reply.ticket == request.ticket, reply.source == request.reading.source,
              reply.frame == request.frame, reply.sequence == request.reading.sequence,
              reply.estimatedUSD.isFinite, (0...AdviceAllowance.reserve).contains(reply.estimatedUSD),
              (1...1152).contains(reply.tokens), let plan = plan, valid(plan) else {
            end(.failed, "云端建议与当前任务或预算不符。"); return
        }
        estimate += reply.estimatedUSD
        adviceTokens += reply.tokens
        pendingRequest = nil
        adviceJob = nil
        advising = false
        advised = true
        next = clock() + 0.51
        let proposed = WorkspacePlan(source: reply.source, sequence: reply.sequence,
                                     goal: plan.goal, x: reply.x, y: reply.y)
        guard proposed == WorkspacePlan.checked(request, provider: LocalLayoutProvider()) else {
            end(.failed, "云建议坐标与当前目标不一致。"); return
        }
        stage(proposed, request: request)
        if phase == .review { message = "云建议已通过本地校验，请重新确认模拟步骤。" }
    }

    private func requestPlan(_ frame: WorkspaceReading, program: WorkspaceProgram) {
        guard worker == nil else {
            message = "上一规划正在退出，等待新的观察后再规划。旧结果不会采用。"
            return
        }
        guard attempts < 8 else { end(.failed, "已达到本轮规划上限。"); return }
        attempts += 1
        let request = LayoutRequest(reading: frame, program: program, index: receipts.count, prior: receipts,
                                    capabilities: available.intersection(program.goals.dropFirst(receipts.count).flatMap { $0.tools }))
        let provider = self.provider
        if program.goals.count == 1 && provider is LocalLayoutProvider {
            stage(WorkspacePlan.checked(request, provider: provider), request: request)
            return
        }
        requestedAt = clock()
        pendingRequest = request
        phase = .planning
        message = "根据当前画面和已核验步骤生成建议…"
        let job = Task.detached(priority: .userInitiated) { () -> WorkspacePlan? in
            guard !Task.isCancelled else { return nil }
            return WorkspacePlan.checked(request, provider: provider)
        }
        worker = job
        layoutBusy = true
        Task { @MainActor [weak self] in
            let result = await job.value
            guard let self = self else { return }
            self.worker = nil
            self.layoutBusy = false
            guard self.pendingRequest?.ticket == request.ticket,
                  self.phase == .planning, !job.isCancelled else { return }
            self.poll()
            guard self.phase == .planning, self.pendingRequest?.ticket == request.ticket else { return }
            self.pendingRequest = nil
            self.stage(result, request: request)
        }
    }

    private func stage(_ result: WorkspacePlan?, request: LayoutRequest) {
        let frame = request.reading
        guard request.supported, available.isSuperset(of: request.capabilities),
              let goal = goal, request.index == receipts.count, let current = feed(),
              fresh(frame), continuous(current), stillFirst(current), let candidate = result,
              candidate == planner(goal, frame), candidate == WorkspacePlan.local(goal, frame),
              candidate.matches(frame), candidate.matches(current) else {
            end(.failed, "建议与目标、来源或坐标不符。"); return
        }
        plan = candidate
        let guardNow = { [weak self] in self?.valid(candidate) == true }
        let task = board ?? BoardTask(clock: clock)
        guard task.released, !task.draining, task.boardRevision == (receipts.last?.revision ?? 0),
              receipts.last.map({ $0.board == task.boardID }) ?? true else {
            end(.failed, "画板状态与回执不一致。"); return
        }
        if task.phase != .idle { task.clear() }
        let ok: Bool
        switch goal.intent {
        case .click, .scroll:
            let lines: Int?
            if case let .scroll(n) = goal.intent { lines = n } else { lines = nil }
            ok = task.proposeMarker(board: task.boardID, x: candidate.x, y: candidate.y,
                                    scroll: lines, current: guardNow)
        case .enter(let sample, let select):
            ok = task.proposeEntry(board: task.boardID, x: candidate.x, y: candidate.y,
                                   sample: sample, select: select, current: guardNow)
        }
        guard ok, let id = task.token else { end(.failed, "目标在规划时发生变化。"); return }
        board = task
        steps = candidate.steps
        phase = .review
        cooling = clock() < next
        message = replacements == 0 ? "本地计划已定位，请逐步审核。" : "已重新生成本地计划，旧确认已撤销，请重新核对坐标。"
        reviewStep(id, frame: current)
    }

    /// Only observation-only work may be retried. Preserve the approved prefix,
    /// the absolute deadline and every spent slot. Never restart a provider call.
    private func relocate(_ frame: WorkspaceReading, reason: String, gap: Bool = false) -> Bool {
        guard !committed, dispatch == nil, !advising, !advised, !requiresReconciliation,
              !draining, released, attempts < 8, relocations < 2, replacements == 0,
              attemptedIndex != receipts.count, pinned == frame.source, pinnedWindow == frame.window,
              fresh(frame), clock() < (deadline ?? 0), (0..<10).contains(clock() - started),
              phase == .locating || phase == .review || phase == .planning else { return false }
        if gap {
            guard !gapRecoveryUsed, let previous = last, frame.sequence > previous.sequence,
                  frame.timestamp > previous.timestamp, frame.losses >= previous.losses,
                  clock() - lastArrival <= 2, (program?.goals.count ?? 0) > 1,
                  (frame.losses != previous.losses || frame.sequence - previous.sequence > 1) else { return false }
            gapRecoveryUsed = true
        }
        revokeStep()
        pendingRequest = nil
        // Synchronous providers may ignore cancellation. Retain the slot until
        // their actual exit; revocation below still takes effect immediately.
        worker?.cancel()
        board?.stop()
        token = nil
        steps = []
        plan = nil
        replacements += 1
        relocations += 1
        next = clock() + 0.75
        locatingSince = clock()
        last = frame
        lastArrival = locatingSince
        anchors = labels(frame)
        cooling = true
        phase = .locating
        recoveryNote = "已重新定位 \(relocations)/2 次 · 旧审核失效"
        message = reason + "，等待新帧复核，需重新确认。"
        return true
    }

    func poll() {
        guard active, let goal = goal else { return }
        let live = feed()
        if let live = live, live.window != pinnedWindow || live.source != pinned {
            end(.failed, "来源或窗口位置已变化，请重新提交任务。"); return
        }
        guard let frame = live, let previous = last else { interrupt("来源中断或缺少有效观察。"); return }
        record(frame)
        if let cause = discontinuity(frame) {
            if relocate(frame, reason: cause, gap: true) { return }
            interrupt(cause + "，已停止。"); return
        }
        guard let remaining = program, missing(remaining).isEmpty else {
            interrupt("可用动作范围发生变化，旧确认已撤销。请核对已完成步骤后修改任务。")
            return
        }
        let advanced = previous.sequence != frame.sequence
        if advanced { last = frame; lastArrival = clock(); anchors = labels(frame) }
        if cooling && clock() >= next { cooling = false }
        if phase == .locating {
            if let checkpoint = suspended {
                guard advanced else { return }
                guard let plan = plan, let board = board, valid(plan), plan.matches(frame),
                      stillFirst(frame), frame.target(plan.goal.label) == checkpoint.observation.target(plan.goal.label),
                      let approval = board.reviewRemainder(after: checkpoint.receipt, next: checkpoint.step) else {
                    end(.stopped, "无法核对已完成步骤或原目标，停止且不重放。")
                    return
                }
                suspended = nil
                phase = .review
                message = "原目标与回执已复核，请重新确认剩余步骤。"
                reviewStep(approval, frame: frame)
                return
            }
            if condition != nil && clock() - locatingSince >= 8 {
                interrupt("等待画面条件或稳定目标超时，未执行当前目标。")
                return
            }
            guard advanced else { return }
            guard let ordered = program?.ordered(from: receipts.count, in: frame),
                  let earlier = program?.ordered(from: receipts.count, in: previous),
                  ordered.goals == earlier.goals,
                  let candidate = WorkspacePlan.local(ordered.goals[receipts.count], frame),
                  candidate.matches(previous) else {
                if condition == nil && clock() - locatingSince > 3 {
                    interrupt(namedWindow ? "请核对识别区域、大小写和完整标签。同名目标请指定左侧或右侧。" : "目标缺失、重复或定位不稳定。")
                }
                return
            }
            program = ordered
            requestPlan(frame, program: ordered)
            return
        }
        if let rule = condition, !rule.holds(frame) {
            if !advanced || !relocate(frame, reason: "画面条件已改变") {
                end(.failed, "画面条件不再满足，已撤销审核，已提交的步骤不会重放。")
            }
            return
        }
        if phase == .planning {
            guard let request = pendingRequest, clock() - requestedAt < 1.5,
                  fresh(request.reading) else { interrupt("等待规划超时，已丢弃旧建议。"); return }
            if !stillFirst(frame) || WorkspacePlan.local(goal, request.reading)?.matches(frame) != true {
                if advising { interrupt("规划期间目标移动，云建议已撤销。"); return }
                if !advanced || !relocate(frame, reason: "规划期间布局发生变化") {
                    end(.failed, "规划期间布局再次变化。")
                }
            }
            return
        }
        guard let plan = plan, let board = board else { end(.failed, "审核状态失效。"); return }
        guard plan.matches(frame), stillFirst(frame) else {
            if advised { end(.failed, "目标已变化，云建议已失效。"); return }
            if !advanced || !relocate(frame, reason: "目标位置已变化") {
                end(.failed, "目标已变化，停止后续步骤。")
            }
            return
        }
        if phase == .review {
            if let snapshot = frozen, !(0...1).contains(date().timeIntervalSince(snapshot.offer.captured)) {
                discardPreview()
                message = "预览已过期，请重新固定当前帧。"
            }
            if stepTicket != nil && !(0..<1.5).contains(clock() - stepStarted) {
                end(.failed, "逐步规划超时，未发出新动作。")
            } else if let boundary = waitAfter, frame.sequence > boundary, let approval = board.token {
                waitAfter = nil
                reviewStep(approval, frame: frame)
            }
            return
        }
        guard phase == .pending || phase == .checking else { return }
        guard let pending = dispatch, pending.window == frame.window,
              pending.step == plan.reviewedStep(verified) else {
            end(.failed, "执行上下文已失效，停止且不重放。"); return
        }
        let execution = pending.execution
        if phase == .pending {
            execution.pollReceipt()
            if execution.outcome == .awaitingReceipt { return }
            guard execution.outcome == .awaitingObservation, board.verified.count == verified + 1 else {
                end(.failed, "未能确认执行结果，已停止且不重放。"); return
            }
            phase = .checking
            message = "模拟回执已到，等待操作后的新帧核对目标…"
            return
        }
        let outcome = execution.observe(frame.dispatchObservation, targetMatches: plan.matches(frame))
        if outcome == .awaitingObservation { return }
        guard outcome == .verified else { end(.failed, "回执和新帧无法核对，停止且不重放。"); return }
        guard steps.indices.contains(verified), board.boardRevision == UInt64(evidence.count + 1) else {
            end(.failed, "步骤与回执不一致。"); return
        }
        dispatch = nil
        feedback = board.memorySummary
        verifiedSteps.append(.init(revision: board.boardRevision, observation: frame.sequence,
                                   target: goal.label.rawValue, tool: pending.step.tool.rawValue))
        evidence.append(Evidence(id: board.boardRevision, action: steps[verified], frame: frame.sequence, summary: feedback))
        verified += 1
        if board.phase == .complete {
            receipts.append(WorkspaceReceipt(target: goal, source: frame.source, sequence: frame.sequence,
                board: board.boardID, revision: board.boardRevision, feedback: feedback))
            if receipts.count == program?.goals.count {
                end(.complete, "模拟回执与新帧目标均已核对，按键已释放。")
                return
            }
            // The receipt frame is only the first sample for the next goal.
            // Drop all prior approvals and bind the next plan to a newer observation.
            board.clear()
            self.plan = nil
            token = nil
            steps = []
            verified = 0
            committed = false
            advised = false
            replacements = 0
            started = clock()
            locatingSince = started
            phase = .locating
            message = "上个目标已核验。" + locatingMessage
        } else {
            guard let approval = board.token else { end(.failed, "缺少下一步审核凭据。"); return }
            phase = .review
            message = "新帧中目标仍在，请审核下一步。"
            reviewStep(approval, frame: frame)
        }
    }

    private func revokeStep() {
        frozen = nil
        flashApproval = nil
        generation = UUID()
        stepTicket = nil
        waitAfter = nil
        stepJob?.cancel()
        stepJob = nil
    }

    /// No approval is exposed while a model is resolving the next action.
    /// The downstream board still has to pass its own fresh-frame checks.
    private func reviewStep(_ approval: UUID, frame: WorkspaceReading) {
        guard namedWindow else { token = approval; return }
        token = nil
        guard route == .memory, phase == .review, stepJob == nil, stepTicket == nil,
              !requiresReconciliation, released, !draining,
              let plan = plan, let step = plan.reviewedStep(verified), let board = board,
              board.matches(step, approval: approval, revision: UInt64(completed)),
              verifiedSteps.count == completed, continuous(frame), stillFirst(frame),
              let offer = WindowStepOffer(task: planning.task, generation: generation, plan: plan, reading: frame, step: step,
                allowed: available.intersection(plan.goal.tools.dropFirst(verified)), verified: verifiedSteps)
        else { end(.failed, "下一步的目标、动作范围、回执或请求限额不符。"); return }
        guard planning.limit - stepRequests >= total - completed else {
            end(.failed, "剩余规划额度不足以覆盖未完成步骤，已停止，未追加操作。")
            return
        }
        if stepImage != nil {
            #if canImport(SkyAgentFlashKit)
            guard slots >= total - completed else {
                end(.failed, "工作台名额不足以完成剩余步骤，未请求云端。"); return
            }
            flashApproval = approval
            message = "仅审核当前一步。预览与发送均需手动操作。"
            #else
            end(.failed, "当前版本不支持逐帧审核。")
            #endif
            return
        }
        stepRequests += 1
        stepStarted = clock()
        stepTicket = offer.ticket
        message = "根据最新画面与已核验回执评估下一步…"
        let session = planning
        stepJob = Task { @MainActor [weak self] in
            let result: Result<WindowStepOffer.Decision,ModelError>
            do { result = .success(try await session.resolve(offer)) }
            catch { result = .failure(error as? ModelError ?? .invalidResponse) }
            guard !Task.isCancelled, let self = self, self.stepTicket == offer.ticket else { return }
            self.stepJob = nil
            self.poll()
            guard self.stepTicket == offer.ticket, self.phase == .review,
                  session.task == offer.task, self.generation == offer.generation else { return }
            switch result {
            case .success(let choice): self.acceptStep(choice, offer: offer, approval: approval)
            case .failure(let error):
                let reason: String
                switch error {
                case .timeout: reason = "规划超时"
                case .busy: reason = "上一规划尚未退出"
                case .unsupported where session.modelName != nil: reason = "未找到匹配且已驻留的本地模型"
                case .forbidden where session.modelName != nil: reason = "合成帧已失效或来源不符"
                case .transport where session.modelName != nil: reason = "本机 Ollama 未响应"
                case .forbidden, .unsupported: reason = "规划器权限或能力不匹配"
                case .budget: reason = "规划额度已用完"
                case .cancelled: reason = "规划已取消"
                default: reason = "规划响应无效"
                }
                self.end(.failed, reason + "，已停止，未授权新动作。")
            }
        }
    }

    func discardPreview() { frozen = nil }

    #if canImport(SkyAgentFlashKit)
    func freeze(_ approval: UUID) {
        poll()
        guard phase == .review, flashApproval == approval, token == nil, stepTicket == nil,
              let image = stepImage, let frame = last, continuous(frame), stillFirst(frame),
              let plan = plan, let step = plan.reviewedStep(verified),
              board?.matches(step, approval: approval, revision: UInt64(completed)) == true,
              let offer = WindowStepOffer(task: planning.task, generation: generation, plan: plan, reading: frame,
                step: step, allowed: available.intersection(plan.goal.tools.dropFirst(verified)), verified: verifiedSteps)
        else { return }
        frozen = nil
        guard AdviceAllowance.shared.stepReady else { message = "两次发送至少间隔 2 秒。"; return }
        guard let pixels = image(offer), pixels.width == 960, pixels.height == 540 else {
            message = "没有对应的合成帧，请等待下一帧。"; return
        }
        frozen = FrozenStep(offer: offer, image: pixels)
        message = "只发送预览中的过滤帧和本步参数。1 秒内有效。"
    }

    private func eligible(_ offer: WindowStepOffer, _ approval: UUID) -> Bool {
        guard phase == .review, route == .memory, !requiresReconciliation, released,
              offer.task == planning.task, offer.generation == generation, verifiedSteps == offer.verified,
              let live = feed(), live.source == offer.source, continuous(live), stillFirst(live),
              live.sequence >= offer.observation, live.timestamp >= offer.captured,
              (0...1).contains(date().timeIntervalSince(offer.captured)),
              let plan = plan, plan.matches(live), let step = plan.reviewedStep(verified),
              step.allowed(by: available),
              board?.matches(step, approval: approval, revision: UInt64(completed)) == true else { return false }
        return true
    }

    func submitFlash(_ advisor: FlashStepAdvisor, approval: UUID, ticket: UUID, credential: String) {
        poll()
        guard stepImage != nil, flashApproval == approval, let snapshot = frozen,
              snapshot.offer.ticket == ticket, stepJob == nil, stepTicket == nil, token == nil,
              (1...512).contains(credential.utf8.count), credential.utf8.allSatisfy({ (33...126).contains($0) })
        else { return }
        let offer = snapshot.offer
        frozen = nil
        guard eligible(offer, approval),
              let query = try? WorkbenchQuery(ticket: ticket, image: snapshot.image, x: offer.x, y: offer.y,
                tool: offer.tool, lines: offer.lines, sample: offer.sample, duration: offer.milliseconds,
                verified: offer.verified.count),
              slots >= total - completed, AdviceAllowance.shared.stepReady, AdviceAllowance.shared.reserve(ticket)
        else { end(.failed, "帧、动作参数或云端名额失效，未发送。"); return }
        flashApproval = nil
        adviceCount += 1
        stepRequests += 1
        stepStarted = clock()
        stepTicket = ticket
        message = "正在审核本帧。停止后拒绝迟到结果，已发送的请求可能计费。"
        stepJob = Task { @MainActor [weak self] in
            guard !Task.isCancelled, self?.stepTicket == ticket else { return }
            guard self?.eligible(offer, approval) == true else {
                self?.end(.failed, "发送前观察失效。"); return
            }
            let reply = try? await advisor.decide(query, credential: credential)
            guard !Task.isCancelled, let self = self, self.stepTicket == ticket else { return }
            self.stepJob = nil
            self.poll()
            guard self.stepTicket == ticket, self.phase == .review, self.generation == offer.generation else { return }
            guard let reply = reply, reply.ticket == ticket, reply.x == offer.x, reply.y == offer.y,
                  let choice = WindowStepOffer.Decision(rawValue: reply.decision ?? ""),
                  reply.tokens > 0, reply.tokens <= 1152, (0...AdviceAllowance.reserve).contains(reply.estimateUSD)
            else { self.end(.failed, "云审核失败、超时或回执不符。未重试。"); return }
            self.adviceTokens += reply.tokens
            self.estimate += reply.estimateUSD
            self.acceptStep(choice, offer: offer, approval: approval)
        }
    }
    #endif

    private func acceptStep(_ decision: WindowStepOffer.Decision, offer: WindowStepOffer, approval: UUID) {
        stepTicket = nil
        guard (0..<1.5).contains(clock() - stepStarted),
              let frame = feed(), continuous(frame), frame.source == offer.source,
              frame.sequence >= offer.observation, frame.timestamp >= offer.captured,
              (0...2).contains(date().timeIntervalSince(offer.captured)),
              let plan = plan, plan.matches(frame), stillFirst(frame), verifiedSteps == offer.verified,
              let step = plan.reviewedStep(verified), available.contains(step.tool),
              board?.matches(step, approval: approval, revision: UInt64(completed)) == true else {
            end(.failed, "逐步建议无效或过期，未授权新动作。"); return
        }
        switch decision {
        case .propose:
            token = approval
            message = "建议已核对观察 #\(offer.observation) 与 \(completed) 步回执，请确认下一步。"
        case .observe:
            guard waitCount < 2 else { end(.failed, "已达到补充观察上限，不再发出请求。"); return }
            waitCount += 1
            waitAfter = frame.sequence
            message = "等待更新的观察（\(waitCount)/2），未授权动作。"
        case .stop:
            end(.stopped, "规划器建议停止，没有继续执行。")
        }
    }

    func approve(_ id: UUID) {
        poll()
        guard phase == .review, token == id, !cooling, let board = board,
              steps.indices.contains(verified), evidence.count < total,
              dispatch == nil, let frame = last else { return }
        guard route == .memory, let plan = plan, let expected = plan.reviewedStep(verified),
              expected.allowed(by: available), plan.goal.tools.indices.contains(verified), plan.goal.tools[verified] == expected.tool,
              let box = frame.target(plan.goal.label), let live = feed(), continuous(live),
              live.sequence == frame.sequence, live.timestamp == frame.timestamp,
              live.target(plan.goal.label) == box, plan.matches(live), stillFirst(live),
              (0...1).contains(date().timeIntervalSince(live.timestamp)),
              board.matches(expected, approval: id, revision: UInt64(evidence.count)) else {
            interrupt("执行前目标、位置或审核步骤已失效。"); return
        }
        guard let execution = ReviewedDispatch(board, approval: id, step: expected,
            observation: live.dispatchObservation, revision: UInt64(evidence.count),
            now: date, clock: clock, fresh: { [weak self] in self?.valid(plan) == true }) else {
            interrupt("执行前观察失效。"); return
        }
        dispatch = Dispatch(window: live.window, step: expected, position: box, observed: live.timestamp,
                            execution: execution)
        token = nil
        committed = true
        phase = .pending
        next = clock() + 0.51
        cooling = true
        message = "仅在内存画板模拟…"
        guard execution.submitMemory() else {
            if execution.outcome == .refused && execution.releaseConfirmed && verified == 0 {
                dispatch = nil
                committed = false
                interrupt("本目标首步在提交前被拒绝。")
            } else {
                end(.failed, "当前步骤无法核实，已停止。不会重放已提交的步骤。")
            }
            return
        }
    }
}

private extension WorkspacePlan {
    func reviewedStep(_ index: Int) -> BoardTask.ReviewedStep? {
        if index == 0 { return .click(x, y) }
        switch (index, goal.intent) {
        case (1, .scroll(let lines)): return .scroll(x, y, lines)
        case (1, .enter(let sample, _)): return .sample(sample)
        case (2, .enter(_, true)): return .shiftRight(100)
        default: return nil
        }
    }
}


private extension WorkspaceReading {
    var dispatchObservation: ReviewedDispatch.Observation {
        let scope: ReviewedDispatch.Scope = window.map { .workspace(pid: $0.pid, window: $0.number) } ?? .memory
        return .init(scope: scope, generation: source, sequence: sequence, timestamp: timestamp)
    }
}
