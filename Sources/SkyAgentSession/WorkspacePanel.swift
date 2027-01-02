import SwiftUI
import SkyAgentModels

@MainActor struct WorkspacePanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var amendment = ""
    @StateObject private var review: WorkspaceReview
    private let stopCapture: (@MainActor () -> Void)?
    private let allowsLayoutAdvice: Bool
    private let edit: (@MainActor () -> Void)?
    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(taskID: UUID, goal: String, feed: @escaping WorkspaceFeed, windowFeed: WindowQuery.Feed? = nil, stepProvider: ModelProvider, stepImage: WorkbenchImage? = nil, stopCapture: (@MainActor () -> Void)?, allowsLayoutAdvice: Bool = false, edit: (@MainActor () -> Void)? = nil) {
        self.edit = edit
        self.allowsLayoutAdvice = allowsLayoutAdvice && !WindowQuery.handles(goal)
        _review = StateObject(wrappedValue: WorkspaceReview(goal, feed: feed, windowFeed: windowFeed, stepProvider: stepProvider, stepImage: stepImage, taskID: taskID))
        self.stopCapture = stopCapture
    }

    @ViewBuilder private var statusSection: some View {
        if review.layoutBusy && review.phase != .planning {
            Text("后台规划正在退出，旧结果不会采用。停止已生效；退出前不能启动替代规划。")
                .font(.caption).foregroundStyle(.secondary)
        }
        if review.requiresReconciliation {
            Label("最后一步结果未核实，请核对后再提交。不会自动重放。", systemImage: "exclamationmark.triangle")
                .foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
        } else if !review.recoveryNote.isEmpty {
            Text(review.recoveryNote).font(.caption).foregroundStyle(.secondary)
        }
        if !review.continuityNote.isEmpty {
            DisclosureGroup("观察诊断") {
                Text(review.continuityNote).font(.caption).monospacedDigit()
            }
        }
        if review.namedWindow {
            Text(review.planningSummary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        #if canImport(SkyAgentFlashKit)
        if let id = review.flashApproval {
            StepConsent(review: review, approval: id).id(id)
        }
        #endif
        Text(review.message).foregroundColor(review.phase == .failed ? .red : .primary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(review.stepImage != nil ? "合成工作台 · DeepSeek 逐帧审核" : review.namedWindow ? "选定窗口 · 仅本地文字定位" : "合成工作台 · 本地识别", systemImage: "viewfinder").font(.title2.bold())
            Text("仅模拟操作。画板回执与新帧中的目标位置分别核验，不会改变窗口内容。")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if review.total > 0 {
                        HStack {
                            Text(review.spatial ? "按当前画面从左到右" : "按任务顺序").font(.headline)
                            Spacer()
                            Text("已核验 \(review.completed)/\(review.total) 步").monospacedDigit()
                        }
                        if !review.toolSummary.isEmpty {
                            Text(review.toolSummary).font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(review.completed), total: Double(review.total))
                        ForEach(review.itinerary.indices, id: \.self) { i in
                            Label(review.itinerary[i], systemImage: i < review.receipts.count ? "checkmark.circle.fill" :
                                  i == review.receipts.count ? "scope" : "circle")
                        }
                    }
                    if let number = review.observationNumber {
                        Text("本地观察 #\(number) · 位置示意").font(.caption).foregroundStyle(.secondary)
                        if let location = review.location { Text(location).font(.caption) }
                        WorkspaceMap(anchors: review.anchors, focus: review.focus)
                    }
                    if !review.evidence.isEmpty {
                        Text(review.feedback).font(.callout)
                        DisclosureGroup("已核验的步骤") {
                            ForEach(review.evidence) { item in
                                VStack(alignment: .leading) {
                                    Text("\(item.id). \(item.action) · 观察 #\(item.frame)")
                                    Text(item.summary).font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    if review.editable {
                        HStack {
                            TextField("仅填写剩余目标，例如筛选，然后查看详情", text: $amendment)
                            Button("替换剩余计划") { if review.amend(amendment) { amendment = "" } }
                                .disabled(amendment.isEmpty)
                        }
                    }
                    if !review.steps.isEmpty && review.active {
                        Divider()
                        ForEach(review.steps.indices, id: \.self) { i in
                            Label(review.steps[i], systemImage: i < review.verified ? "checkmark.circle.fill" :
                                i == review.verified ? "arrow.right.circle" : "circle")
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: review.flashApproval == nil ? 320 : 105)
            if review.phase == .review, review.token != nil, review.steps.indices.contains(review.verified) {
                Label(((review.advised || review.stepImage != nil) ? "云建议 · " : "本地 · ") + (review.focus ?? "") + " · " + review.steps[review.verified],
                      systemImage: "scope").font(.headline)
                Text(review.confirmationDetail).font(.caption).foregroundStyle(.secondary)
            }
            #if canImport(SkyAgentFlashKit)
            if allowsLayoutAdvice, review.canAsk, let id = review.token, let sequence = review.observationNumber {
                WorkspaceConsent(review: review, approval: id, sequence: sequence).id(id)
            }
            if review.adviceCount > 0 {
                Text(String(format: "工作台云端名额剩 %d/4 · 已核验 %d tokens · 峰时估算 $%.7f",
                            review.slots, review.adviceTokens, review.estimate))
                    .font(.caption).monospacedDigit()
            }
            #endif
            statusSection
            HStack {
                if review.canBegin {
                    Button(review.canRecover ? "重新审核当前目标" : review.phase == .paused ? "重新定位并审核" : "读取新观察") { review.begin() }
                }
                if let id = review.token, review.phase == .review {
                    Button("确认并模拟第 \(review.completed + 1) 步") { review.approve(id) }
                        .buttonStyle(.borderedProminent).disabled(review.cooling)
                }
                if review.canPause { Button("暂停") { review.pause() } }
                if let edit = edit { Button("修改任务") { review.stop(); edit(); dismiss() } }
                Button("停止", role: .destructive) { review.stop() }
                Spacer()
                if let stop = stopCapture { Button("停止采集") { review.stop(); stop() } }
                Button("关闭") { review.stop(); dismiss() }
            }
        }
        .padding(20).frame(width: 560)
        .onReceive(ticker) { _ in if review.active { review.poll() } }
        .onDisappear { review.stop() }
    }
}

#if canImport(SkyAgentFlashKit)
@MainActor private struct StepConsent: View {
    @ObservedObject var review: WorkspaceReview
    let approval: UUID
    @State private var enabled = false
    @State private var secret = ""
    var body: some View {
        VStack(alignment: .leading) {
            Toggle("允许本步预览后发往 DeepSeek · 每次预留估算 $0.0005", isOn: $enabled)
                .onChange(of: enabled) { if !$0 { secret = ""; review.discardPreview() } }
            if enabled {
                HStack {
                    SecureField("仅本次使用的凭证", text: $secret)
                    Button("固定预览") { review.freeze(approval) }.disabled(secret.isEmpty)
                }
                if let frozen = review.frozen {
                    HStack {
                        Image(decorative: frozen.image, scale: 1).resizable().scaledToFit().frame(height: 120)
                        VStack(alignment: .leading) {
                            Text("工作台 #\(frozen.offer.observation) · \(frozen.offer.captured, style: .time)")
                            Text("\(review.steps.indices.contains(review.verified) ? review.steps[review.verified] : frozen.offer.tool) · (\(frozen.offer.x), \(frozen.offer.y))")
                            Button("仅发送这帧一次") {
                                let input = secret
                                enabled = false
                                secret = ""
                                review.submitFlash(OfficialStepAdvisor(), approval: approval,
                                                   ticket: frozen.offer.ticket, credential: input)
                            }.disabled(secret.isEmpty)
                        }.font(.caption)
                    }
                }
            }
        }.onDisappear { secret = ""; review.discardPreview() }
    }
}
#endif

/// Diagram drawn only from eligible regions. No pixels or OCR transcript.
private struct WorkspaceMap: View {
    let anchors: [WorkspaceReview.Anchor]
    let focus: String?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.09))
                ForEach(anchors) { anchor in
                    let current = focus == anchor.id
                    Text(anchor.id).font(.callout.weight(.medium))
                        .frame(width: max(48, size.width * anchor.box.width), height: 26)
                        .background(current ? Color.accentColor : Color.secondary.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 5))
                        .foregroundColor(current ? .white : .primary)
                        .position(x: min(size.width - 24, max(24, anchor.box.midX * size.width)),
                                  y: min(size.height - 13, max(13, anchor.box.midY * size.height)))
                }
            }
        }.frame(height: 78)
    }
}

#if canImport(SkyAgentFlashKit)
/// A separate field lifetime for each uncommitted target. No credential on the review model.
@MainActor private struct WorkspaceConsent: View {
    @ObservedObject var review: WorkspaceReview
    let approval: UUID
    let sequence: Int
    @State private var enabled = false
    @State private var credential = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("DeepSeek 核对本目标 · 仅本次", isOn: $enabled)
                .onChange(of: enabled) { if !$0 { credential = "" } }
            if enabled {
                Text("仅发送合成工作台 #\(sequence) 的标签中心、当前目标和完成步数。无原图。单次预留 $0.0005，本进程工作台最多 4 次，估算非账单。")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                HStack {
                    SecureField("临时凭证", text: $credential)
                    Button("发送本帧布局一次") {
                        let input = credential
                        credential = ""
                        enabled = false
                        review.ask(FlashLayoutAdvisor(), approval: approval, observation: sequence, credential: input)
                    }.disabled(credential.isEmpty || credential.utf8.count > 512)
                }
            }
        }
        .onDisappear { credential = ""; enabled = false }
    }
}
#endif
