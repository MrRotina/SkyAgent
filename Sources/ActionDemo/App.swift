import SwiftUI
import AppKit
#if SWIFT_PACKAGE
import SkyAgentActions
#endif

@main @MainActor struct ActionLabApp: App {
    var body: some Scene {
        Window("SkyAgent · 动作实验室", id: "board") {
            SimulationPanel()
        }.windowResizability(.contentSize)

    }
}
