import SwiftUI
import AppKit

@main @MainActor struct ActionLabApp: App {
    @StateObject private var lab = Lab(executor: MockExecutor())
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        Window("SkyAgent · 动作实验室", id: "board") {
            ActionPanel(lab: lab)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    lab.cancel(emergency: true)
                }
        }.windowResizability(.contentSize)
        .onChange(of: phase) { if $0 != .active { lab.cancel(emergency: true) } }
    }
}
