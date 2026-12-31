import SkyAgentFlashKit
import SkyAgentActions
import SkyAgentSessionKit
import SwiftUI
import SkyAgentCapture
import SkyAgentCore

@MainActor
struct CaptureView: View {
    @ObservedObject var model: CaptureViewModel

    @State private var clock = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    @State private var home = TaskHome()
    @StateObject private var pair = PairPresentation()

    var body: some View {
        #if SYNTHETIC_TEST
        if model.controllerHome {
            VStack(alignment: .leading, spacing: 14) {
                Text("ClickTarget · 专用签名宿主").font(.title2.bold())
                if !ClickTargetPolicy.nativeEnabled {
                    Text("原生投递已由构建策略锁定 · 权限通过后仍仅可模拟").font(.caption)
                }
                Text(model.controllerNotice).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if model.preparingController {
                        Button("取消连接") { model.cancelPreparation() }
                    } else if model.state == .starting {
                        Button("取消启动") { model.stop() }
                    } else if model.canStop {
                        Button("停止并撤销", role: .destructive) { model.stop() }
                    } else {
                        Button("连接并准备模拟") { model.prepareController() }.disabled(!model.canConfigure)
                        if ClickTargetPolicy.nativeEnabled {
                            if ClickTargetHost.nativeAttemptAvailable {
                                Button("准备单次系统点击") { model.prepareController(native: true) }
                                    .disabled(!model.canConfigure)
                            } else {
                                Text("本进程单次机会已使用 · 请核对结果，禁止重放")
                            }
                        }
                    }
                    Spacer()
                    Text(status)
                }
                if case .failed(let reason) = model.state { Text(reason).foregroundStyle(.red) }
                preview
            }
            .padding(20).frame(minWidth: 680, minHeight: 550)
            .onReceive(clock) { _ in model.poll() }
        } else { homeContent }
        #else
        homeContent
        #endif
    }

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let fixture = model.fixtureReview {
                FixtureStatus(review: fixture)
            } else {
                TaskComposer(home: $home, workbenchActive: model.workspaceActive, workspace: { [weak model] in model?.workspaceReading() },
                             windowFeed: model.windowQueryFeed, resolver: model.instructionResolver, marker: { [weak model] in model?.bindMarker() }, feed: { [weak model] in model?.taskReading() },
                             claim: { [weak model] in model?.claimSyntheticMatch() },
                             stopCapture: model.canStop ? { [weak model] in model?.stop() } : nil)
            }
            Divider()
            HStack {
                Label(status, systemImage: statusIcon).foregroundStyle(statusColor)
                Spacer()
                Toggle("开发者模式", isOn: $home.diagnostics).toggleStyle(.switch)
                if model.state == .starting {
                    Button("取消启动") { model.stop() }
                } else if model.canStop || model.state == .stopping {
                    if model.canPauseWindow { Button("暂停预览") { model.pauseWindow() } }
                    Button("停止采集") { model.stop() }.tint(.red)
                        .buttonStyle(.borderedProminent).disabled(!model.canStop)
                } else {
                    if model.paused {
                        Button("结束预览") { model.discardPause() }
                    } else {
                        Button("启动合成工作台") {
                            home.suggestWorkspaceGoal()
                            model.startSynthetic(workspace: true)
                        }.disabled(!model.canConfigure)
                    }
                    Button(model.paused ? "重新采集此窗口" : "开始采集") { model.start() }.disabled(!model.canStart)
                }
            }
            HStack {
                Button(model.refreshing ? "正在刷新…" : "刷新来源") { model.refresh() }
                    .disabled(!model.canConfigure)
                Picker("采集来源", selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
                    Text("请选择显示器或窗口").tag("")
                    ForEach(model.sources) { source in
                        Text(source.name).tag(source.id)
                    }
                }
                .disabled(model.sources.isEmpty || !(model.canConfigure || model.canStop))
            }
            if model.canConfigure && model.selectedID.hasPrefix("window:") {
                HStack {
                    Toggle("仅本次启用文字定位", isOn: $model.localQueryRequested)
                    if model.localQueryRequested {
                        Picker("识别区域", selection: $model.maskTop) {
                            Text("上半窗").tag(false)
                            Text("下半窗").tag(true)
                        }.frame(width: 170)
                    }
                    Spacer()
                }
            }
            if home.diagnostics && !model.workspaceActive && model.fixtureReview == nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            DesktopActionButton()
                            Button("专用合成采集") { model.startSynthetic() }
                                .disabled(!model.canConfigure)
                            if !model.canStop { modelButton }
                            else {
                                Button("双帧离线审核") {
                                    pair.open(diagnostics: home.diagnostics, makeFeed: model.makeSyntheticPairFeed)
                                }
                            }
                        }
                        if pair.unavailable {
                            Text("请启动专用合成采集，等待 640 或 960 宽的新帧后重试。")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        settings
                        metrics
                    }
                }.frame(maxHeight: 195)
            }
            if model.paused {
                Text("采集已停止，旧帧与授权已清除。重新采集不会恢复旧任务。").font(.callout)
            } else if model.workspaceActive {
                Text("合成工作台 · 5 FPS · 本地 OCR 2 Hz · 仅模拟操作 · 下半屏已过滤")
                    .font(.callout).foregroundStyle(.secondary)
            } else if model.localQueryActive {
                Text("本地文字定位 · " + (model.maskTop ? "下半窗" : "上半窗") + " · 2 Hz · 仅内存模拟，已禁用选帧发送")
                    .font(.callout).foregroundStyle(.secondary)
            } else if model.ocrRate > 0 {
                Text("本地 OCR 已启用 · 感知遮罩仅用于识别，预览和选帧保留原图。")
                    .font(.callout).foregroundStyle(.orange)
            }
            preview
            if case let .failed(message) = model.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Label(model.localQueryActive ? "本次窗口任务仅在本机处理，停止后清除观察。" : model.previewOnly ? "当前仅本地观察，无系统控制。发送窗口原图需另行确认。" : "默认本地处理。切换来源会停止采集。", systemImage: "lock.shield")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.canStop && model.fixtureReview == nil && !model.workspaceActive && !model.localQueryActive && model.selectedID.hasPrefix("window:") { modelButton }
            }
        }
        .sheet(item: $pair.sheet) { review in
            PairReviewPanel(model: review, stopCapture: model.stop)
        }
        .onChange(of: home.diagnostics) { if !$0 { pair.close() } }
        .onDisappear { pair.close() }
        .padding(20)
        .frame(minWidth: 680, minHeight: 550)
        .background {
            if model.state == .running {
                Color.clear.onReceive(clock) { _ in model.poll() }
            }
        }
    }

    private var modelButton: some View {
        ModelButton(session: model.testing, capturing: model.canStop, prepare: model.prepareFrame)
            .disabled(!(model.canConfigure || (model.canStop && model.selectedID.hasPrefix("window:"))))
    }

    @ViewBuilder private var settings: some View {
        HStack {
            Picker("目标 FPS", selection: $model.fps) {
                ForEach([5, 10, 15, 30], id: \.self) { rate in Text(String(rate)).tag(rate) }
            }.pickerStyle(.segmented)
            Picker("最大宽度", selection: $model.maximumWidth) {
                ForEach([640, 960, 1280, 1920, 2560, 3840], id: \.self) { width in
                    Text("\(String(width)) px").tag(width)
                }
            }.frame(width: 190)
        }.disabled(!model.canConfigure)

        HStack {
            Picker("本地 OCR", selection: $model.ocrRate) {
                Text("关闭").tag(0)
                ForEach([1, 2, 5, 10], id: \.self) { rate in Text("\(rate) Hz").tag(rate) }
            }.pickerStyle(.segmented)
            Picker("感知遮罩", selection: $model.maskTop) {
                Text("下半屏").tag(false)
                Text("上半屏").tag(true)
            }.frame(width: 180)
        }.disabled(!model.canConfigure)

        if model.ocrRate > 0 {
            let info = model.perception
            HStack {
                Text(String(format: "OCR %.1f FPS · %.0f ms", info.fps, info.observation?.latencyMS ?? 0))
                Text("文字区域 \(info.observation?.elements.count ?? 0) · 变化块 \(info.observation?.changedRegions.count ?? 0) · 覆盖 \(info.replaced) · 失败 \(info.failures)")
            }.font(.caption).monospacedDigit()
        }
    }

    @ViewBuilder private var metrics: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                metricValues
                Spacer(minLength: 4)
                timestamp
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 18) { metricValues }
                timestamp
            }
        }
        .font(.callout)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)

        HStack {
            Text("帧到预览")
            if model.frame != nil || model.latency.p95 > 0 {
                Text(String(format: "P50 %.1f ms    P95 %.1f ms", model.latency.p50, model.latency.p95))
            } else {
                Text("等待样本")
            }
            Spacer()
        }.font(.callout).monospacedDigit()

    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(model.frame == nil ? Color.secondary.opacity(0.07) : Color.black)
            if let frame = model.frame {
                Image(decorative: frame.image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("所选来源实时预览")
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "display")
                        .font(.system(size: 34, weight: .light))
                        .accessibilityHidden(true)
                    Text(previewPlaceholder)
                        .font(.callout)
                }
                .foregroundStyle(.secondary)
                .padding()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 130, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var metricValues: some View {
        Text("FPS \(model.metrics.framesPerSecond, format: .number.precision(.fractionLength(1)))")
        Text("接收 \(model.metrics.receivedFrames)")
        Text("覆盖 \(model.metrics.overwrites)")
        Text("转换失败 \(model.metrics.conversionFailures)")
        if model.metrics.width > 0, model.metrics.height > 0 {
            Text("\(model.metrics.width) × \(model.metrics.height)")
                .accessibilityLabel("分辨率 \(model.metrics.width) 乘 \(model.metrics.height)")
        }
    }

    private var timestamp: some View {
        Group {
            if let frame = model.frame {
                Text("最新帧 \(frame.capturedAt, format: .dateTime.hour().minute().second())")
            } else {
                Text("尚无预览帧")
            }
        }
        .foregroundStyle(.secondary)
    }

    private var previewPlaceholder: String {
        switch model.state {
        case .idle: return "刷新来源，选择显示器或窗口后开始采集"
        case .starting: return "正在连接屏幕采集"
        case .running: return "正在等待第一帧"
        case .stopping: return "正在结束采集"
        case .failed: return "采集已中断"
        }
    }

    private var status: String {
        switch model.state {
        case .idle: return model.paused ? "预览已暂停" : "未采集"
        case .starting: return "启动中"
        case .running: return "采集中"
        case .stopping: return "停止中"
        case .failed: return "采集失败"
        }
    }

    private var statusIcon: String {
        switch model.state {
        case .idle: return "circle"
        case .starting, .stopping: return "hourglass"
        case .running: return "record.circle"
        case .failed: return "exclamationmark.circle"
        }
    }

    private var statusColor: Color {
        switch model.state {
        case .idle: return .secondary
        case .starting, .stopping: return .orange
        case .running: return .green
        case .failed: return .red
        }
    }
}

@MainActor struct FixtureStatus: View {
    @ObservedObject var review: ClickTargetReview

    private var status: String {
        switch review.phase {
        case .idle: return "未连接"
        case .watching: return "等待连续标记"
        case .review: return "等待审核，失焦或位置变化即撤销"
        case .pending:
            if let count = review.visualCount { return "已收到回执，核对后续画面 \(count)/2" }
            return "等待专用控制器回执"
        case .simulated: return "模拟已核对 · 系统投递 0 次"
        case .verified: return "回执与新画面均已核实"
        case .uncertain: return "结果未知，不会重放"
        case .blocked: return "身份、焦点、时效或回执失效，已停止"
        case .stopped: return "已停止"
        }
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(review.native ? "ClickTarget · 真实单击" : "ClickTarget · 仅模拟").font(.headline)
                Text(status)
            }
            Spacer()
            if let id = review.approval, let p = review.localPoint {
                Button((review.native ? "确认真实点击" : "审核模拟点击") + " (\(Int(p.x)), \(Int(p.y)))") { review.confirm(id) }
            }
            Button("撤销", role: .destructive) { review.stop() }
        }
    }
}
