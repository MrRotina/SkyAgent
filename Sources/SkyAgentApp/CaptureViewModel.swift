import SkyAgentSessionKit
import SkyAgentActions
import SkyAgentFlashKit
import SkyAgentPerception
import Foundation
import SkyAgentCore
import SkyAgentCapture
import SwiftUI

@MainActor
final class CaptureViewModel: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case running
        case stopping
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var frame: PreviewFrame?
    @Published private(set) var metrics = CaptureMetrics()

    @Published private(set) var sources: [CaptureSource] = []
    @Published private(set) var selectedID = "" {
        didSet { if oldValue != selectedID { localQueryRequested = false } }
    }
    @Published var localQueryRequested = false
    private var localQuerySource: String?
    var localQueryActive: Bool {
        canPauseWindow && localQuerySource == selectedID && pipeline != nil
    }
    @Published private(set) var refreshing = false
    @Published private var pausedWindow: CaptureSource?
    var paused: Bool { pausedWindow != nil && canConfigure }
    var canPauseWindow: Bool {
        canStop && !synthetic.active && !fixtureBound && selectedID.hasPrefix("window:") &&
            sources.contains { $0.id == selectedID }
    }
    var previewOnly: Bool { canStop && !synthetic.active && !fixtureBound }

    // Pause tears down the stream and invalidates every approval. Resume starts
    // a new generation after the capture service checks the exact source again.
    func pauseWindow() {
        guard canPauseWindow, let source = sources.first(where: { $0.id == selectedID }) else { return }
        pausedWindow = source
        beginStop(errorMessage: nil)
    }

    func discardPause() {
        guard paused else { return }
        pausedWindow = nil
        selectedID = ""
        revokeFrame()
    }

    @Published var fps = 15
    @Published var maximumWidth = 1280
    @Published private(set) var latency = PreviewLatency()

    @Published var ocrRate = 0
    @Published var maskTop = false
    @Published private(set) var perception = PerceptionSnapshot()
    private var pipeline: PerceptionPipeline?

    private var workbenchEpoch = WorkspaceWindowEpoch()

    private func clearPerception() {
        localQuerySource = nil
        workbenchEpoch = WorkspaceWindowEpoch()
        capture.frameSink = nil
        pipeline?.cancel()
        pipeline = nil
        perception = PerceptionSnapshot()
    }

    let testing = DesktopSession()
    private let synthetic = SyntheticSource()
    private var epoch = UUID()
    private var matchedFrame: Date?

    func claimSyntheticMatch() -> SyntheticFeed? {
        guard let stamp = matchedFrame, (0...120).contains(Date().timeIntervalSince(stamp)),
              taskReading() != nil else { return nil }
        matchedFrame = nil
        let original = epoch
        return { [weak self] in
            guard let self = self, self.epoch == original,
                  (0...120).contains(Date().timeIntervalSince(stamp)) else { return nil }
            return self.taskReading()
        }
    }

    // Pull only on explicit review. Never attach a cloud worker to the capture callback.
    private let pairReview = PairReviewSlot()
    private let markerStream = MarkerStream()

    private func dedicatedPreview() -> SyntheticPairFeed.Snapshot? {
        guard fixtureReview == nil, !synthetic.workspace, !exiting, state == .running, let frame = frame else { return nil }
        return SyntheticPairFeed.Snapshot(running: canStop, helperActive: synthetic.active,
            helperID: synthetic.id, selectedID: selectedID, epoch: epoch,
            image: frame.image, timestamp: frame.capturedAt, arrival: frame.receivedUptime)
    }

    func bindMarker() -> MarkerLease? {
        let baseline = capture.metrics()
        let generation = epoch
        let lease = markerStream.bind(read: { [weak self] in self?.dedicatedPreview() },
                          losses: { [weak self] in
            guard let self = self, let preview = self.frame else { return nil }
            return self.capture.reviewLosses(for: preview)
        })
        lease?.lossCause = { [weak self] in
            guard let self = self, self.epoch == generation else { return .detached }
            let current = self.capture.metrics()
            if current.conversionFailures != baseline.conversionFailures { return .conversion }
            if current.overwrites != baseline.overwrites { return .replaced }
            return nil
        }
        return lease
    }

    func makeSyntheticPairFeed() -> SyntheticPairFeed? {
        pairReview.replace { [weak self] in self?.dedicatedPreview() }
    }

    func taskReading() -> SyntheticReading? {
        guard !synthetic.workspace, canStop, synthetic.active, synthetic.id == selectedID, selectedID.hasPrefix("window:"),
              let reading = pipeline?.snapshot().observation else { return nil }
        return SyntheticReading(epoch: epoch, timestamp: reading.timestamp, changes: reading.changedRegions.count)
    }

    var workspaceActive: Bool { synthetic.workspace && synthetic.active && canStop }

    private func observationWindow() -> WorkspaceReading.Window? {
        guard state == .running, !fixtureBound else { return nil }
        if workspaceActive, synthetic.id == selectedID { return synthetic.workbenchWindow() }
        guard localQueryActive else { return nil }
        return SyntheticSource.selectedWindow(selectedID)
    }

    var workbenchImage: WorkbenchImage? {
        guard workspaceActive, synthetic.id == selectedID else { return nil }
        let generation = epoch, id = selectedID
        return { [weak self] offer in
            guard let self = self, self.epoch == generation, self.selectedID == id,
                  self.workspaceActive, self.synthetic.id == id, !self.exiting,
                  let window = self.observationWindow() else { return nil }
            self.workbenchEpoch.observe(window, at: Date())
            guard self.workbenchEpoch.source(for: offer.captured, now: Date()) == offer.source else { return nil }
            return self.pipeline?.filteredWorkbenchImage(sequence: offer.observation, timestamp: offer.captured)
        }
    }

    var windowQueryFeed: WindowQuery.Feed? {
        guard workspaceActive || localQueryActive else { return nil }
        let generation = epoch, id = selectedID
        return { [weak self] query in
            guard let self = self, self.epoch == generation, self.selectedID == id,
                  self.workspaceActive || self.localQueryActive else { return nil }
            return self.readObservation(query)
        }
    }

    var instructionResolver: WindowInstruction.Resolver? {
        guard let feed = windowQueryFeed else { return nil }
        return { [weak self] text in
            guard let snapshot = self?.pipeline?.snapshot(), let observation = snapshot.observation,
                  observation.elements.count <= 64 else { throw WindowInstruction.Failure.stale }
            // Ground only against the observation used for extraction, not
            // a newer OCR result arriving during parsing.
            return try WindowInstruction(text: text, labels: observation.elements.map { $0.text }, feed: { query in
                guard let reading = feed(query),
                      reading.matches(sequence: snapshot.completed, timestamp: observation.timestamp) else { return nil }
                return reading
            })
        }
    }

    func workspaceReading() -> WorkspaceReading? {
        guard workspaceActive, synthetic.id == selectedID else { return nil }
        return readObservation(nil)
    }

    private func readObservation(_ query: WindowQuery?) -> WorkspaceReading? {
        let current = observationWindow()
        workbenchEpoch.observe(current, at: Date())
        guard let window = current,
              let snapshot = pipeline?.snapshot(), let reading = snapshot.observation,
              let generation = workbenchEpoch.source(for: reading.timestamp, now: Date()),
              let failures = capture.openConversionFailures, reading.elements.count <= 64 else { return nil }
        let regions: [WorkspaceReading.Region]
        if let query = query {
            guard let matches = query.regions(reading.elements.map { ($0.text, $0.bounds, $0.confidence) })
            else { return nil }
            regions = matches
        } else {
            guard workspaceActive else { return nil }
            regions = reading.elements.compactMap {
                WorkspaceReading.Region(text: $0.text, bounds: $0.bounds, confidence: $0.confidence)
            }
        }
        return WorkspaceReading(source: generation, sequence: snapshot.completed, timestamp: reading.timestamp,
            losses: failures + UInt64(snapshot.failures + snapshot.replaced), window: window,
            counters: .init(overwritten: UInt64(capture.metrics().overwrites), conversions: failures,
                            replaced: UInt64(snapshot.replaced), failed: UInt64(snapshot.failures)),
            regions: regions)
    }

    func startSynthetic(workspace: Bool = false) {
        guard canConfigure else { return }
        pausedWindow = nil
        refreshing = true
        selectedID = ""
        sources = []
        Task {
            do {
                try synthetic.launch(workspace: workspace)
                for _ in 0..<20 {
                    try await Task.sleep(nanoseconds: 100_000_000)
                    guard !exiting, synthetic.active else { break }
                    let available = try await capture.sources()
                    guard !exiting else { break }
                    if let match = synthetic.bind(available) {
                        sources = [match]
                        selectedID = match.id
                        refreshing = false
                        start()
                        return
                    }
                }
                state = .failed("专用合成窗口不可用，已停止。")
            } catch {
                state = .failed(error.localizedDescription)
            }
            refreshing = false
            synthetic.stop()
        }
    }

    @Published private(set) var controllerNotice = ""
    #if SYNTHETIC_TEST
    @Published private(set) var controllerHome = false
    @Published private(set) var preparingController = false
    private var pairedHost: ClickTargetHost?
    private var preparingJob: Task<Void,Never>?
    private var operatorPanel: FixtureOperator?

    func showControllerHome() {
        controllerHome = true
        controllerNotice = "专用 ClickTarget · 默认零投递模拟 · 启动前检查配对与独立权限"
    }

    func prepareController(native: Bool = false) {
        guard controllerHome, canConfigure, pairedHost == nil, !synthetic.active, !preparingController,
              !native || ClickTargetPolicy.nativeEnabled else { return }
        guard CGPreflightScreenCaptureAccess() else {
            controllerNotice = "SkyAgent 当前未获录屏权限，未启动。"
            return
        }
        guard let host = ClickTargetHost() else {
            controllerNotice = "缺少专用配对清单或宿主身份不符，未启动。"
            return
        }
        pairedHost = host
        preparingController = true
        refreshing = true
        controllerNotice = "正在核对签名和控制器独立权限…"
        sources = []
        selectedID = ""
        preparingJob = Task { @MainActor in
            do {
                let attachment = try await host.prepare(native: native)
                guard let source = try await capture.clickTargetSource(attachment.source),
                      source.id == attachment.source, !exiting, pairedHost === host,
                      !Task.isCancelled, attachment.available() else { throw ClickTargetHost.Failure.target }
                sources = [source]
                selectedID = source.id
                preparingController = false
                preparingJob = nil
                refreshing = false
                controllerNotice = "已锁定专用目标，等待视觉确认。"
                start(attached: attachment)
            } catch {
                guard pairedHost === host else { return }
                host.cancel()
                preparingController = false
                preparingJob = nil
                refreshing = false
                pairedHost = nil
                switch error {
                case ClickTargetHost.Failure.pair:
                    controllerNotice = "控制器配对或签名校验失败，未投递。"
                case ClickTargetHost.Failure.timeout:
                    controllerNotice = "专用控制器握手超时，未投递。"
                case ClickTargetHost.Failure.target:
                    controllerNotice = "无法确认专用目标身份或窗口，未投递。"
                case ClickTargetHost.Failure.unavailable:
                    controllerNotice = "专用控制器不可用，未投递。"
                case ClickTargetHost.Failure.exhausted:
                    controllerNotice = "本次专用系统单击名额已用完，未重试。"
                case ClickTargetHost.Failure.permission:
                    controllerNotice = "控制器未通过独立辅助功能及事件权限检查，未尝试更改权限。"
                default:
                    controllerNotice = "无法核实签名、专用窗口或连接，未投递。"
                }
            }
        }
    }

    func cancelPreparation() {
        preparingJob?.cancel()
        preparingJob = nil
        pairedHost?.cancel()
        pairedHost = nil
        preparingController = false
        refreshing = false
        controllerNotice = "已取消专用连接。"
    }
    #endif

    @Published private(set) var fixtureReview: ClickTargetReview?

    /// Called only by a host that owns the signed test pair. A manually selected
    /// window or SyntheticPattern never creates this attachment.
    private func attachController(_ attachment: ClickTargetReview.Attachment) {
        guard canStop, fixtureReview == nil, !synthetic.active,
              selectedID == attachment.source, let failures = capture.openConversionFailures else { return }
        let id = selectedID
        let binding = epoch
        let review = ClickTargetReview()
        review.attach(attachment) { [weak self] in
            guard let self = self else { return false }
            return self.canStop && self.epoch == binding && self.selectedID == id &&
                !self.synthetic.active && self.capture.openConversionFailures == failures
        }
        if review.phase == .watching {
            #if SYNTHETIC_TEST
            guard let panel = FixtureOperator(review: review, target: attachment.bounds) else {
                review.stop()
                return
            }
            operatorPanel = panel
            #endif
            fixtureReview = review
            // A fixture cannot also be the selected cloud or marker source.
            markerStream.stop()
            pairReview.revoke()
            testing.resetSource(capturing: true)
        }
    }

    private var fixtureBound = false

    private func revokeFrame() {
        fixtureReview?.stop()
        if let review = fixtureReview {
            if review.phase == .uncertain {
                controllerNotice = review.handoff + " · 结果未知，请人工核对。禁止自动重放。"
            } else if review.phase == .stopped {
                controllerNotice = review.handoff + " · 已撤销许可"
            }
        }
        fixtureReview = nil
        #if SYNTHETIC_TEST
        operatorPanel?.orderOut(nil)
        operatorPanel = nil
        #endif
        markerStream.stop()
        pairReview.revoke()
        matchedFrame = nil
        epoch = UUID()
        testing.resetSource(capturing: true)
    }

    func prepareFrame() {
        guard localQuerySource == nil, !fixtureBound, !synthetic.workspace, fixtureReview == nil else { return }
        if canConfigure { testing.resetSource(capturing: false); return }
        let generation = epoch
        guard canStop, selectedID.hasPrefix("window:"),
              let source = sources.first(where: { $0.id == selectedID }),
              let frame = frame else {
            testing.resetSource(capturing: true)
            return
        }
        let dedicated = synthetic.id == source.id
        testing.freeze(frame.image, at: frame.capturedAt, source: source.name, synthetic: dedicated, onSyntheticMatch: { [weak self] stamp in
            guard let self = self, self.epoch == generation, dedicated, self.synthetic.active,
                  self.synthetic.id == source.id, self.selectedID == source.id, self.canStop else { return }
            self.matchedFrame = stamp
        }, verify: { [weak self] in
            guard let self = self, self.epoch == generation,
                  let current = try? await self.capture.sources() else { return false }
            return current.contains(where: { $0.id == source.id && $0.name == source.name })
        }) { [weak self] in
            guard let self = self else { return false }
            return self.epoch == generation && self.canStop && self.selectedID == source.id &&
                (!dedicated || (self.synthetic.active && self.synthetic.id == source.id))
        }
    }

    private let capture = MacScreenCapture()
    private var transition: Task<Void, Never>?
    private var exiting = false
    private var lastMetricsUpdate: TimeInterval = 0
    private var startupError: String?

    init() {
        capture.onRuntimeError = { [weak self] message in
            self?.handleRuntimeError(message)
        }
    }

    var needsShutdown: Bool {
        #if SYNTHETIC_TEST
        if preparingController || pairedHost != nil { return true }
        #endif
        return transition != nil || state == .running
    }

    var canConfigure: Bool {
        guard !exiting, !refreshing, transition == nil else { return false }
        switch state {
        case .idle, .failed: return true
        case .starting, .running, .stopping: return false
        }
    }

    var canStart: Bool {
        canConfigure && sources.contains { $0.id == selectedID }
    }

    func refresh() {
        guard canConfigure else { return }
        localQueryRequested = false
        refreshing = true
        Task { @MainActor in
            do {
                sources = try await capture.sources()
                if let suspended = pausedWindow, !sources.contains(suspended) {
                    pausedWindow = nil
                    selectedID = ""
                    state = .failed("暂停的窗口已消失或标题改变，请重新选择。")
                    refreshing = false
                    return
                }
                if !sources.contains(where: { $0.id == selectedID }) { selectedID = "" }
                state = sources.isEmpty ? .failed("没有可用来源，请刷新重试。") : .idle
            } catch {
                pausedWindow = nil
                sources = []
                selectedID = ""
                state = .failed(error.localizedDescription)
            }
            refreshing = false
        }
    }

    func select(_ id: String) {
        guard (canConfigure || canStop), id != selectedID else { return }
        pausedWindow = nil
        revokeFrame()
        selectedID = id
        // A new source always requires a fresh Start, especially for displays.
        if canStop { stop() }
    }

    var canStop: Bool {
        !exiting && state == .running && transition == nil
    }

    func start() { start(attached: nil) }

    /// A benchmark host may transfer a prepared child only after explicit
    /// selection. Failure never falls through to regular capture.
    func start(attached: ClickTargetReview.Attachment?) {
        guard canStart, let source = sources.first(where: { $0.id == selectedID }) else {
            attached?.disconnect()
            return
        }
        if let suspended = pausedWindow {
            pausedWindow = nil
            guard attached == nil, source == suspended, !synthetic.active else {
                attached?.disconnect()
                selectedID = ""
                state = .failed("暂停来源已失效，请重新选择窗口。")
                return
            }
        }
        if let input = attached {
            guard input.source == selectedID, !synthetic.active, input.available() else {
                input.disconnect()
                #if SYNTHETIC_TEST
                cancelPreparation()
                #endif
                sources = []
                selectedID = ""
                state = .failed("专用目标与控制器未配对，已拒绝采集。")
                return
            }
        }
        revokeFrame()
        fixtureBound = attached != nil
        let local = synthetic.workspace && synthetic.id == selectedID
        let config = attached == nil
            ? CaptureConfiguration(framesPerSecond: local ? 5 : fps, maximumWidth: local ? 960 : maximumWidth)
            : CaptureConfiguration(framesPerSecond: 15, maximumWidth: 640)
        latency = PreviewLatency()
        frame = nil
        metrics = CaptureMetrics()
        lastMetricsUpdate = 0
        startupError = nil
        clearPerception()
        let named = localQueryRequested && attached == nil && !synthetic.active && selectedID.hasPrefix("window:")
        localQueryRequested = false
        if named { localQuerySource = selectedID }
        if attached == nil && (local || named || ocrRate > 0) {
            let mask = CGRect(x: 0, y: !local && maskTop ? 0 : 0.5, width: 1, height: 0.5)
            let worker = PerceptionPipeline(rate: (local || named) ? 2 : ocrRate, masked: [mask], refineLocalLabels: named, keepWorkbenchImage: local)
            pipeline = worker
            capture.frameSink = { [weak worker] image, date, arrival in
                worker?.offer(image, timestamp: date, arrival: arrival)
            }
        }
        abortStart = false
        state = .starting
        transition = Task { @MainActor in
            do {
                try await capture.start(configuration: config, source: source)
                if abortStart { await finish(startupError) }
                else if let startupError {
                    await finish(startupError)
                } else {
                    state = .running
                }
            } catch {
                await finish(abortStart && error is CancellationError ? startupError : error.localizedDescription)
            }
            transition = nil
            if abortStart {
                attached?.disconnect()
                abortStart = false
                controllerNotice = "启动已取消。"
                return
            }
            if let input = attached {
                attachController(input)
                if fixtureReview == nil {
                    input.disconnect()
                    if canStop { beginStop(errorMessage: "目标已失效，未进入操作审核。") }
                }
            }
        }
    }

    private var abortStart = false
    func stop() {
        if state == .starting {
            abortStart = true
            capture.cancelPendingStart()
            revokeFrame()
            clearPerception()
            state = .stopping
            transition?.cancel()
            return
        }
        guard canStop else { return }
        if fixtureBound { controllerNotice = "正在撤销并停止专用会话。" }
        beginStop(errorMessage: nil)
    }

    func poll() {
        guard state == .running, !exiting else { return }
        fixtureReview?.tick()
        if fixtureBound, let review = fixtureReview {
            switch review.phase {
            case .simulated:
                controllerNotice = "控制器模拟确认 · 零系统事件"
                beginStop(errorMessage: nil); return
            case .verified:
                controllerNotice = "专用目标回执与随后视觉变化均已核实"
                beginStop(errorMessage: nil); return
            case .uncertain:
                controllerNotice = review.handoff + " · 提交后结果未知，禁止重放。"
                beginStop(errorMessage: controllerNotice); return
            case .blocked:
                controllerNotice = review.handoff + " · 已撤销 · " + review.refusal
                beginStop(errorMessage: controllerNotice); return
            case .stopped:
                controllerNotice = "已撤销本次审核，未保留投递许可。"
                beginStop(errorMessage: nil); return
            default: break
            }
        }
        if let latest = capture.takeLatestFrame() {
            latency.record(milliseconds: max(0, Date().timeIntervalSince(latest.capturedAt)) * 1000)
            frame = latest
            if let review = fixtureReview {
                review.observe(source: selectedID, image: latest.image, capturedAt: latest.capturedAt)
            } else { markerStream.poll() }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMetricsUpdate >= 0.25 {
            if workspaceActive || localQueryActive {
                let current = observationWindow()
                workbenchEpoch.observe(current, at: Date())
            }
            metrics = capture.metrics()
            if let pipeline { perception = pipeline.snapshot() }
            lastMetricsUpdate = now
        }
    }

    func shutdown() async {
        exiting = true
        if state == .starting { stop() }
        #if SYNTHETIC_TEST
        if preparingController { cancelPreparation() }
        #endif
        revokeFrame()
        clearPerception()
        frame = nil
        await transition?.value
        if state == .running {
            state = .stopping
            await finish(nil)
        }
        synthetic.stop()
    }

    private func handleRuntimeError(_ message: String) {
        if state == .starting {
            startupError = message
            return
        }
        guard state == .running, transition == nil else { return }
        beginStop(errorMessage: message)
    }

    private func finish(_ message: String?) async {
        revokeFrame()
        if fixtureBound || synthetic.id != nil { sources = []; selectedID = "" }
        #if SYNTHETIC_TEST
        if fixtureBound {
            pairedHost?.cancel()
            pairedHost = nil
        }
        #endif
        fixtureBound = false
        frame = nil
        var failures = [message].compactMap { $0 }
        do {
            try await capture.stop()
        } catch {
            failures.append("停止清理失败：\(error.localizedDescription)")
        }
        // Keep the captured window alive until ScreenCaptureKit has detached.
        synthetic.stop()
        metrics = capture.metrics()
        metrics.framesPerSecond = 0
        if !failures.isEmpty {
            pausedWindow = nil
            selectedID = ""
        }
        state = failures.isEmpty ? .idle : .failed(failures.joined(separator: " · "))
    }

    private func beginStop(errorMessage: String?) {
        revokeFrame()
        clearPerception()
        state = .stopping
        frame = nil
        transition = Task { @MainActor in
            await finish(errorMessage)
            transition = nil
        }
    }
}
