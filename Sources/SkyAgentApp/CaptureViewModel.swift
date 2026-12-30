import SkyAgentSessionKit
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
    @Published private(set) var selectedID = ""
    @Published private(set) var refreshing = false
    @Published var fps = 15
    @Published var maximumWidth = 1280
    @Published private(set) var latency = PreviewLatency()

    @Published var ocrRate = 0
    @Published var maskTop = false
    @Published private(set) var perception = PerceptionSnapshot()
    private var pipeline: PerceptionPipeline?

    private func clearPerception() {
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
        guard !synthetic.workspace, !exiting, state == .running, let frame = frame else { return nil }
        return SyntheticPairFeed.Snapshot(running: canStop, helperActive: synthetic.active,
            helperID: synthetic.id, selectedID: selectedID, epoch: epoch,
            image: frame.image, timestamp: frame.capturedAt, arrival: frame.receivedUptime)
    }

    func bindMarker() -> MarkerLease? {
        markerStream.bind(read: { [weak self] in self?.dedicatedPreview() },
                          losses: { [weak self] in
            guard let self = self, let preview = self.frame else { return nil }
            return self.capture.reviewLosses(for: preview)
        })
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

    func workspaceReading() -> WorkspaceReading? {
        guard workspaceActive, selectedID.hasPrefix("window:"), synthetic.id == selectedID,
              let window = synthetic.workbenchWindow(),
              let snapshot = pipeline?.snapshot(), let reading = snapshot.observation,
              let failures = capture.openConversionFailures, reading.elements.count <= 64 else { return nil }
        return WorkspaceReading(source: epoch, sequence: snapshot.completed, timestamp: reading.timestamp,
            losses: failures + UInt64(snapshot.failures + snapshot.replaced), window: window,
            regions: reading.elements.compactMap {
                WorkspaceReading.Region(text: $0.text, bounds: $0.bounds, confidence: $0.confidence)
            })
    }

    func startSynthetic(workspace: Bool = false) {
        guard canConfigure else { return }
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

    private func revokeFrame() {
        markerStream.stop()
        pairReview.revoke()
        matchedFrame = nil
        epoch = UUID()
        testing.resetSource(capturing: true)
    }

    func prepareFrame() {
        guard !synthetic.workspace else { return }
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
        transition != nil || state == .running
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
        refreshing = true
        Task { @MainActor in
            do {
                sources = try await capture.sources()
                if !sources.contains(where: { $0.id == selectedID }) { selectedID = "" }
                state = sources.isEmpty ? .failed("没有可用来源，请刷新重试。") : .idle
            } catch {
                sources = []
                selectedID = ""
                state = .failed(error.localizedDescription)
            }
            refreshing = false
        }
    }

    func select(_ id: String) {
        guard (canConfigure || canStop), id != selectedID else { return }
        revokeFrame()
        selectedID = id
        // A new source always requires a fresh Start, especially for displays.
        if canStop { stop() }
    }

    var canStop: Bool {
        !exiting && state == .running && transition == nil
    }

    func start() {
        guard canStart, let source = sources.first(where: { $0.id == selectedID }) else { return }
        revokeFrame()
        let local = synthetic.workspace && synthetic.id == selectedID
        let config = CaptureConfiguration(framesPerSecond: local ? 5 : fps, maximumWidth: local ? 960 : maximumWidth)
        latency = PreviewLatency()
        frame = nil
        metrics = CaptureMetrics()
        lastMetricsUpdate = 0
        startupError = nil
        clearPerception()
        if local || ocrRate > 0 {
            let mask = CGRect(x: 0, y: !local && maskTop ? 0 : 0.5, width: 1, height: 0.5)
            let worker = PerceptionPipeline(rate: local ? 2 : ocrRate, masked: [mask])
            pipeline = worker
            capture.frameSink = { [weak worker] image, date, arrival in
                worker?.offer(image, timestamp: date, arrival: arrival)
            }
        }
        state = .starting
        transition = Task { @MainActor in
            do {
                try await capture.start(configuration: config, source: source)
                if let startupError {
                    await finish(startupError)
                } else {
                    state = .running
                }
            } catch {
                await finish(error.localizedDescription)
            }
            transition = nil
        }
    }

    func stop() {
        guard canStop else { return }
        beginStop(errorMessage: nil)
    }

    func poll() {
        guard state == .running, !exiting else { return }
        if let latest = capture.takeLatestFrame() {
            latency.record(milliseconds: max(0, Date().timeIntervalSince(latest.capturedAt)) * 1000)
            frame = latest
            markerStream.poll()
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMetricsUpdate >= 0.25 {
            metrics = capture.metrics()
            if let pipeline { perception = pipeline.snapshot() }
            lastMetricsUpdate = now
        }
    }

    func shutdown() async {
        exiting = true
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
        if synthetic.id != nil { sources = []; selectedID = "" }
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
