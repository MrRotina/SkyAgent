import AppKit
import SwiftUI
import SkyAgentModels

private actor DesktopSpy: FlashTransport {
    enum Mode { case success, authentication, slow, invalid, wrong }
    let mode: Mode
    private(set) var count = 0
    init(_ mode: Mode = .success) { self.mode = mode }
    func post(_ payload: Data) async throws -> Data {
        count += 1
        let object = try JSONSerialization.jsonObject(with: payload) as! [String:Any]
        precondition(object["model"] as? String == "deepseek-flash")
        if mode == .authentication { throw ModelError.authentication }
        if mode == .invalid { return Data("unexpected private error".utf8) }
        if mode == .slow { try await Task.sleep(nanoseconds: 2_000_000_000) }
        let answer = mode == .wrong ? #"{"left":"blue","right":"red"}"# : #"{"left":"red","right":"blue"}"#
        return try JSONSerialization.data(withJSONObject: ["model":"deepseek-flash","choices":[
            ["index":0,"finish_reason":"stop","message":["role":"assistant","content":answer]]],
            "usage":["prompt_tokens":259,"completion_tokens":9,"total_tokens":268,"prompt_cache_hit_tokens":0]])
    }
}

@main @MainActor enum DesktopChecks {
    static func wait(_ session: DesktopSession) async throws {
        for _ in 0..<150 {
            if !session.busy { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("UI did not settle")
    }
    static func main() async throws {
        _ = NSApplication.shared
        let spy = DesktopSpy()
        let ui = DesktopSession { _ in spy }
        let panel = NSHostingView(rootView: ModelPanel(session: ui))
        precondition(panel.fittingSize.width >= 550 && panel.fittingSize.height > 100)
        precondition(!ui.enabled && !ui.canSend && !ui.reserved)
        ui.run(cloud: true)
        precondition(ui.phase == .idle)
        ui.run(cloud: false)
        try await wait(ui)
        precondition(ui.phase == .mockPassed)
        ui.setEnabled(true)
        precondition(!ui.canSend)
        ui.credential = UUID().uuidString
        precondition(ui.canSend)
        ui.setEnabled(false)
        precondition(ui.credential.isEmpty && !ui.canSend)
        ui.setEnabled(true)
        ui.credential = " "
        ui.run(cloud: true)
        precondition(ui.phase == .failed(.missingCredential) && !ui.reserved && ui.credential.isEmpty)
        let zero = await spy.count
        precondition(zero == 0)
        print("PASS panel layout, offline default, explicit consent and credential clearing")
        ui.credential = UUID().uuidString
        ui.run(cloud: true)
        precondition(ui.busy && ui.reserved && ui.credential.isEmpty)
        ui.run(cloud: true)
        try await wait(ui)
        precondition(ui.phase == .correct && !ui.enabled && ui.summary.contains("268") && ui.summary.contains("0.0000885"))
        ui.setEnabled(true)
        ui.run(cloud: true)
        let once = await spy.count
        precondition(!ui.enabled && once == 1)
        let low = DesktopSession(budget: 0) { _ in spy }
        low.setEnabled(true)
        low.credential = UUID().uuidString
        low.run(cloud: true)
        try await wait(low)
        let after = await spy.count
        precondition(low.phase == .failed(.budget) && after == 1)
        print("PASS single-use grant, duplicate clicks, budget and token estimates")
        for (mode, expected) in [(DesktopSpy.Mode.authentication, DesktopSession.Phase.failed(.authentication)),
                                 (.invalid, .failed(.invalidResponse)), (.wrong, .mismatch), (.slow, .failed(.timeout))] {
            let transport = DesktopSpy(mode)
            let screen = DesktopSession(timeout: mode == .slow ? 70 : 1000) { _ in transport }
            screen.setEnabled(true)
            let marker = UUID().uuidString
            screen.credential = marker
            screen.run(cloud: true)
            try await wait(screen)
            let displayed = screen.phase.label + screen.summary
            precondition(screen.phase == expected && !displayed.contains(marker) && !displayed.contains("private"))
        }
        for revoke in [false,true] {
            let slow = DesktopSpy(.slow)
            let screen = DesktopSession { _ in slow }
            screen.setEnabled(true)
            screen.credential = UUID().uuidString
            screen.run(cloud: true)
            try await Task.sleep(nanoseconds: 50_000_000)
            if revoke { screen.setEnabled(false) } else { screen.cancel() }
            try await wait(screen)
            precondition(screen.phase == .cancelled && !screen.enabled && screen.credential.isEmpty)
        }
        print("PASS safe errors, mismatch, timeout, cancel and switch-off")
    }
}
