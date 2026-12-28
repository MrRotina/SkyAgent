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

    var canStart: Bool {
        guard !exiting, transition == nil else { return false }
        switch state {
        case .idle, .failed: return true
        case .starting, .running, .stopping: return false
        }
    }

    var canStop: Bool {
        !exiting && state == .running && transition == nil
    }

    func start() {
        guard canStart else { return }
        metrics = CaptureMetrics()
        lastMetricsUpdate = 0
        startupError = nil
        state = .starting
        transition = Task { @MainActor in
            do {
                try await capture.start(configuration: CaptureConfiguration())
                if let startupError {
                    await capture.stop()
                    state = .failed(startupError)
                } else {
                    state = .running
                }
            } catch {
                await capture.stop()
                state = .failed(error.localizedDescription)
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
            frame = latest
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMetricsUpdate >= 0.25 {
            metrics = capture.metrics()
            lastMetricsUpdate = now
        }
    }

    func shutdown() async {
        exiting = true
        frame = nil
        await transition?.value
        if state == .running {
            state = .stopping
            await capture.stop()
            state = .idle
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

    private func beginStop(errorMessage: String?) {
        state = .stopping
        frame = nil
        transition = Task { @MainActor in
            await capture.stop()
            metrics = capture.metrics()
            state = errorMessage.map(State.failed) ?? .idle
            transition = nil
        }
    }
}
