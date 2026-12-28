import Foundation
import SkyAgentModels

private struct Dummy: CredentialSource {
    let value = UUID().uuidString
    func read() -> String { value }
}

private actor Spy: FlashTransport {
    var calls = 0
    let body: Data
    let failure: ModelError?
    let slow: Bool
    init(_ content: String = #"{"left":"red","right":"blue"}"#, total: Int = 268,
         finish: String = "stop", failure: ModelError? = nil, slow: Bool = false) {
        self.failure = failure
        self.slow = slow
        let dict: [String: Any] = ["model":"deepseek-flash", "choices":[["index":0, "finish_reason":finish,
            "message":["role":"assistant", "content":content]]], "usage":["prompt_tokens":256,
            "completion_tokens":12,"total_tokens":total,"prompt_cache_miss_tokens":256]]
        body = try! JSONSerialization.data(withJSONObject: dict)
    }
    func post(_ payload: Data) async throws -> Data {
        calls += 1
        if slow { try await Task.sleep(nanoseconds: 2_000_000_000) }
        if let failure = failure { throw failure }
        return body
    }
}

private func expect(_ error: ModelError, _ router: ModelRouter, _ request: ModelRequest) async throws {
    do { _ = try await router.run(request); fatalError("unexpected success") }
    catch let caught as ModelError { precondition(error == caught) }
}

@main enum FlashChecks {
    static func main() async throws {
        if CommandLine.arguments.dropFirst().first == "--terminal-probe" {
            let request = try Official(source: Terminal()).prepare(Data())
            guard request.value(forHTTPHeaderField: "Authorization") != nil else { exit(1) }
            print("PASS input only")
            return
        }
        let dummy = Dummy()
        for url in ["http://api.deepseek.com/chat/completions", Official.endpoint + "?x", "https://example.invalid"] {
            do { _ = try Official(source: dummy, endpoint: url); fatalError() } catch ModelError.forbidden {}
        }
        let client = try Official(source: dummy)
        let data = try Flash.payload(.image)
        let req = try client.prepare(data)
        precondition(req.httpMethod == "POST" && req.url?.absoluteString == Official.endpoint)
        precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer " + dummy.value)
        precondition(!String(decoding: data, as: UTF8.self).contains(dummy.value))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: req)
        let redirect = HTTPURLResponse(url: req.url!, statusCode: 307, httpVersion: nil, headerFields: nil)!
        client.urlSession(session, task: task, willPerformHTTPRedirection: redirect,
                          newRequest: URLRequest(url: URL(string:"https://example.invalid")!)) { precondition($0 == nil) }
        task.cancel()
        session.invalidateAndCancel()
        let json = try JSONSerialization.jsonObject(with: data) as! [String:Any]
        precondition(json["model"] as? String == "deepseek-flash" && json["max_tokens"] as? Int == 48)
        precondition(json["stream"] as? Bool == false && json["tools"] == nil)
        precondition(json["thinking"] as? [String:String] == ["type":"disabled"])
        precondition(json["response_format"] as? [String:String] == ["type":"json_object"])
        let messages = json["messages"] as! [[String:Any]]
        let blocks = messages[0]["content"] as! [[String:Any]]
        let png = try Pattern.fixture()
        precondition(messages.count == 1 && blocks.count == 2 && blocks[1]["type"] as? String == "image_url")
        precondition(blocks[1]["image_url"] as? [String:String] == ["url":"data:image/png;base64," + png.base64EncodedString()])
        let observation = try Flash.payload(.observation)
        precondition(!String(decoding: observation, as: UTF8.self).contains("image_url"))
        print("PASS pinned destination, redirect refusal, ephemeral header, image and observation shape")

        let image = ModelRequest(context: .image)
        let spy = Spy()
        func route(_ provider: Flash, timeout: Int = 500) -> ModelRouter {
            ModelRouter(provider: provider, cloudEnabled: true, cloudFixture: .image, timeoutMS: timeout, retries: 2)
        }
        let provider = Flash(transport: spy, consent: .image)
        try await expect(.forbidden, ModelRouter(provider: provider), image)
        try await expect(.forbidden, ModelRouter(provider: provider, cloudEnabled: true), image)
        try await expect(.forbidden, ModelRouter(provider: provider, cloudFixture: .image), image)
        try await expect(.forbidden, route(Flash(transport: spy)), image)
        try await expect(.forbidden, route(provider), ModelRequest(context: .observation))
        try await expect(.forbidden, route(provider), ModelRequest(context: .image, scope: .denied))
        try await expect(.unsupported, route(provider), ModelRequest(context: .image, required: [.video]))
        try await expect(.budget, route(Flash(transport: spy, consent: .image, budgetUSD: 0.00001)), image)
        let before = await spy.calls
        precondition(before == 0)
        let result = try await route(provider).run(image)
        let cost = await provider.estimateUSD
        let usage = await provider.usage
        precondition(result.confidence == 1 && result.id == image.id && usage?.total_tokens == 268)
        precondition(abs(cost! - 0.0000912) < 1e-12 && abs(Rates.offPeak.estimate(0,256,12) - 0.0000456) < 1e-12)
        try await expect(.budget, route(provider), image)
        let once = await spy.calls
        precondition(once == 1)
        print("PASS opt-ins, scope, capabilities, one attempt, estimates and usage")

        for bad in [Spy(#"{"left":"red","right":"blue","action":"click"}"#), Spy(#"{"left":"red","left":"blue"}"#),
                    Spy("invalid"), Spy(total: 267), Spy(finish: "length")] {
            try await expect(.invalidResponse, route(Flash(transport: bad, consent: .image)), image)
        }
        let wrong = Spy(#"{"right":"red","left":"blue"}"#)
        let mismatch = try await route(Flash(transport: wrong, consent: .image)).run(image)
        precondition(mismatch.confidence == 0)
        for (code, error) in [(401,ModelError.authentication),(307,.redirected),(429,.rateLimited),(503,.server),(400,.httpFailure)] {
            do { try Official.check(code); fatalError() } catch let caught as ModelError { precondition(error == caught) }
        }
        let fail = Spy(failure: .transient)
        try await expect(.transient, route(Flash(transport: fail, consent: .image)), image)
        let attempts = await fail.calls
        precondition(attempts == 1)
        try await expect(.timeout, route(Flash(transport: Spy(slow: true), consent: .image), timeout: 50), image)
        let slow = route(Flash(transport: Spy(slow: true), consent: .image))
        let pending = Task { try await slow.run(image) }
        try await Task.sleep(nanoseconds: 40_000_000)
        pending.cancel()
        do { _ = try await pending.value; fatalError() } catch ModelError.cancelled {}
        print("PASS strict results, semantic mismatch, HTTP errors, no retries, timeout and cancellation")
    }
}
