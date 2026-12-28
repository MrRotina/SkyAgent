import AppKit
import SwiftUI

@main
@MainActor
struct SkyAgentApp: App {
    @NSApplicationDelegateAdaptor(SkyAgentAppDelegate.self) private var delegate

    var body: some Scene {
        Window("SkyAgent", id: "capture") {
            CaptureView(model: delegate.model)
        }
        .defaultSize(width: 920, height: 660)
    }
}

@MainActor
final class SkyAgentAppDelegate: NSObject, NSApplicationDelegate {
    let model = CaptureViewModel()
    #if SYNTHETIC_TEST
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await benchmark(model) }
    }
    #endif

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.needsShutdown else { return .terminateNow }
        Task { @MainActor in
            await model.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
