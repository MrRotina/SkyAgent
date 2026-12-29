import AppKit
import SwiftUI
import SkyAgentModels

private actor Receiver: FlashTransport {
    var payloads: [Data] = []
    var delay: Bool
    var answer: String
    init(delay: Bool = false, answer: String = #"{"summary":"合成窗口"}"#) {
        self.delay = delay
        self.answer = answer
    }
    func post(_ payload: Data) async throws -> Data {
        payloads.append(payload)
        if delay { try? await Task.sleep(nanoseconds: 500_000_000) }
        let json: [String:Any] = ["model":"deepseek-flash", "choices":[["index":0,"finish_reason":"stop",
            "message":["role":"assistant","content":answer]]],
            "usage":["prompt_tokens":300,"completion_tokens":10,"total_tokens":310]]
        return try JSONSerialization.data(withJSONObject: json)
    }
}

@main @MainActor enum BridgeChecks {
    static func settle(_ ui: DesktopSession) async throws {
        for _ in 0..<500 {
            if !ui.preparing && !ui.busy { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        fatalError("worker did not settle")
    }

    static func main() async throws {
        let context = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 2560,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 180, width: 320, height: 180))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 320, y: 180, width: 320, height: 180))
        let image = context.makeImage()!
        let time = Date()
        let test = try SelectedFrame(image: image, timestamp: time, source: "fixture", synthetic: true)
        precondition(test.redFirst == false && test.preview?.width == 640 && test.preview?.height == 360)
        let check = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 2560,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        check.draw(test.preview!, in: CGRect(x: 0, y: 0, width: 640, height: 360))
        let a = context.data!.assumingMemoryBound(to: UInt8.self)
        let b = check.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(640*360*4) where i % 4 != 3 { precondition(a[i] == b[i]) }
        for scenario in ["wrong", "expired", "future", "correct"] {
            let matched = scenario != "wrong"
            let stamp = time.addingTimeInterval(scenario == "expired" ? -121 : scenario == "future" ? 120 : 0)
            let answer = matched ? #"{"left":"blue","right":"red"}"# : #"{"left":"red","right":"blue"}"#
            let mock = Receiver(answer: answer)
            let session = DesktopSession { _ in mock }
            var accepted: [Date] = []
            session.freeze(image, at: stamp, source: "fixture", synthetic: true,
                           onSyntheticMatch: { accepted.append($0) }, verify: { true }, valid: { true })
            try await settle(session)
            session.setEnabled(true)
            session.credential = UUID().uuidString
            session.confirm(session.selected!.id, value: true)
            session.run(cloud: true)
            try await settle(session)
            precondition(accepted == (scenario == "correct" ? [time] : []))
            session.run(cloud: true)
            let attempts = await mock.payloads.count
            precondition(attempts == 1 && !session.canSend && !session.enabled && session.credential.isEmpty)
        }
        print("PASS single mock match, expired and future refusal, no replay, field cleared")
        let spy = Receiver()
        let flash = Flash(transport: spy, consent: .image, sample: test)
        let router = ModelRouter(provider: flash, cloudEnabled: true, cloudFixture: .image, windowGrant: UUID())
        do { _ = try await router.run(ModelRequest(context: .image, scope: .confirmedWindow(test.id))); fatalError() }
        catch ModelError.forbidden {}
        print("PASS original RGB, coordinates, reverse color order and wrong grant refusal")
        func prepare(_ ui: DesktopSession, valid: Bool) async throws {
            ui.freeze(image, at: time, source: "local-only-name", synthetic: false, verify: { valid }, valid: { true })
            try await settle(ui)
            guard let selection = ui.selected else { fatalError("no selection") }
            precondition(selection.timestamp == time && !ui.enabled && !ui.canSend)
            ui.setEnabled(true)
            ui.credential = UUID().uuidString
            ui.confirm(UUID(), value: true)
            ui.run(cloud: true)
            precondition(!ui.canSend && !ui.reserved)
            ui.confirm(selection.id, value: true)
            precondition(ui.canSend)
        }
        let stale = DesktopSession { _ in spy }
        try await prepare(stale, valid: false)
        stale.run(cloud: true)
        try await settle(stale)
        let empty = await spy.payloads.isEmpty
        precondition(empty && stale.selected == nil && !stale.enabled)
        let ui = DesktopSession { _ in spy }
        try await prepare(ui, valid: true)
        _ = NSApplication.shared
        let preview = NSHostingView(rootView: FrozenPreview(image: ui.selected!.preview!))
        precondition(preview.fittingSize.height >= 150 && preview.fittingSize.width == 490)
        let panel = NSHostingView(rootView: ModelPanel(session: ui))
        precondition(panel.fittingSize.height >= 500 && panel.fittingSize.height <= 700)
        print("PASS pinned preview with scrollable controls")
        let expected = ui.selected!.png
        ui.run(cloud: true)
        try await settle(ui)
        let sent = await spy.payloads
        precondition(sent.count == 1 && ui.caption == "合成窗口" && !ui.enabled)
        let body = try JSONSerialization.jsonObject(with: sent[0]) as! [String:Any]
        let messages = body["messages"] as! [[String:Any]]
        let content = messages[0]["content"] as! [[String:Any]]
        precondition(content[1]["image_url"] as? [String:String] == ["url":"data:image/png;base64," + expected.base64EncodedString()])
        precondition(!String(decoding: sent[0], as: UTF8.self).contains("local-only-name"))
        print("PASS source revalidation, fresh confirmation, exact preview payload and summary")
        let slow = Receiver(delay: true)
        let switched = DesktopSession { _ in slow }
        try await prepare(switched, valid: true)
        switched.run(cloud: true)
        try await Task.sleep(nanoseconds: 80_000_000)
        switched.resetSource(capturing: true)
        try await settle(switched)
        precondition(switched.selected == nil && switched.caption.isEmpty && switched.credential.isEmpty &&
                     switched.confirmed == nil && !switched.enabled && !switched.canSend)
        switched.freeze(image, at: time, source: "fixture", synthetic: false, verify: { true }, valid: { true })
        switched.resetSource(capturing: true)
        try await settle(switched)
        precondition(switched.selected == nil)
        print("PASS revocation during upload and preparation, late response isolation")
    }
}
