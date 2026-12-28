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
        selectedID = id
        // A new source always requires a fresh Start, especially for displays.
        if canStop { stop() }
    }

    var canStop: Bool {
        !exiting && state == .running && transition == nil
    }

    func start() {
        guard canStart, let source = sources.first(where: { $0.id == selectedID }) else { return }
        let config = CaptureConfiguration(framesPerSecond: fps, maximumWidth: maximumWidth)
        latency = PreviewLatency()
        frame = nil
        metrics = CaptureMetrics()
        lastMetricsUpdate = 0
        startupError = nil
        clearPerception()
        if ocrRate > 0 {
            let mask = CGRect(x: 0, y: maskTop ? 0 : 0.5, width: 1, height: 0.5)
            let worker = PerceptionPipeline(rate: ocrRate, masked: [mask])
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
        clearPerception()
        frame = nil
        await transition?.value
        if state == .running {
            state = .stopping
            await finish(nil)
        }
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
        frame = nil
        var failures = [message].compactMap { $0 }
        do {
            try await capture.stop()
        } catch {
            failures.append("停止清理失败：\(error.localizedDescription)")
        }
        metrics = capture.metrics()
        metrics.framesPerSecond = 0
        state = failures.isEmpty ? .idle : .failed(failures.joined(separator: " · "))
    }

    private func beginStop(errorMessage: String?) {
        clearPerception()
        state = .stopping
        frame = nil
        transition = Task { @MainActor in
            await finish(errorMessage)
            transition = nil
        }
    }
}
