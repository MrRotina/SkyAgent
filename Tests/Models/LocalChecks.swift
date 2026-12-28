import Foundation
import SkyAgentModels

actor Stub: Transport {
    enum Mode { case ok, remote, busy, slow, fail, incomplete, duplicate, extra, range, wrong }
    let mode: Mode
    var calls = [Route]()
    init(_ mode: Mode) { self.mode = mode }
    func call(_ route: Route, body: Data?) async throws -> Data {
        calls.append(route)
        let tags = #"{"models":[{"name":"qwen3.8:27b","size":19442267551}]}"#
        switch route {
        case .tags:
            precondition(body == nil)
            if mode == .remote { return Data(tags.replacingOccurrences(of: "{\"name\"", with: "{\"remote_host\":\"cloud\",\"name\"").utf8) }
            return Data(tags.utf8)
        case .ps:
            return Data((mode == .busy ? tags : #"{"models":[]}"#).utf8)
        case .generate:
            let json = try JSONSerialization.jsonObject(with: body!) as! [String: Any]
            let png = try Ollama.fixture()
            precondition(json["images"] as? [String] == [png.base64EncodedString()])
            precondition(json["model"] as? String == Ollama.tag && json["stream"] as? Bool == false)
            precondition(json["keep_alive"] as? Int == 0 && json["think"] as? Bool == false)
            precondition(json["format"] != nil && json["options"] != nil)
            if mode == .fail { throw URLError(.cannotConnectToHost) }
            if mode == .slow { try await Task.sleep(nanoseconds: 3_000_000_000) }
            var text = #"{"verdict":"changed","confidence":0.8}"#
            if mode == .duplicate { text = #"{"verdict":"changed","confidence":1,"confidence":0}"# }
            if mode == .extra { text = #"{"verdict":"changed","confidence":1,"action":1}"# }
            if mode == .range { text = #"{"verdict":"changed","confidence":2}"# }
            return try JSONSerialization.data(withJSONObject: ["model": mode == .wrong ? "other" : Ollama.tag,
                "response": text, "done": mode != .incomplete, "done_reason": "stop"])
        }
    }
}

@main enum Checks {
    static func main() async throws {
        for address in ["http://localhost:11434", "https://example.invalid", Loopback.origin + "@example.invalid"] {
            do { _ = try Loopback(origin: address); fatalError() } catch ModelError.forbidden {}
        }
        do { _ = try Ollama(model: "other:cloud", transport: Stub(.ok)); fatalError() } catch ModelError.forbidden {}
        let request = ModelRequest(goal: .detectChange, context: .image)
        let stub = Stub(.ok)
        let provider = try Ollama(model: Ollama.tag, transport: stub, memory: { UInt64.max })
        for (enabled, budget, expected) in [(false, 1, ModelError.forbidden), (true, 0, .budget)] {
            let router = ModelRouter(provider: provider, localEnabled: enabled, budget: budget)
            do { _ = try await router.run(request); fatalError() } catch let error as ModelError { precondition(error == expected) }
        }
        let router = ModelRouter(provider: provider, localEnabled: true, budget: 1)
        do { _ = try await router.run(ModelRequest()); fatalError() } catch ModelError.unsupported {}
        let result = try await router.run(request)
        precondition(result.id == request.id && result.verdict == .changed && result.confidence == 0.8)
        do { _ = try await router.run(request); fatalError() } catch ModelError.budget {}
        let calls = await stub.calls
        precondition(calls == [.tags, .ps, .generate])
        print("PASS closed defaults, routing, budget and synthetic image")
        let low = Stub(.ok)
        let blocked = try Ollama(model: Ollama.tag, transport: low, memory: { 0 })
        do { _ = try await ModelRouter(provider: blocked, localEnabled: true).run(request); fatalError() } catch ModelError.insufficientMemory {}
        let lowCalls = await low.calls
        precondition(lowCalls == [.tags, .ps])
        for mode in [Stub.Mode.remote, .busy, .fail, .incomplete, .duplicate, .extra, .range, .wrong, .slow] {
            let spy = Stub(mode)
            let adapter = try Ollama(model: Ollama.tag, transport: spy, memory: { UInt64.max })
            let route = ModelRouter(provider: adapter, localEnabled: true, timeoutMS: mode == .slow ? 100 : 1000)
            let expected: ModelError = mode == .remote ? .forbidden : mode == .busy ? .busy : mode == .slow ? .timeout : .invalidResponse
            do { _ = try await route.run(request); fatalError() } catch let error as ModelError { precondition(error == expected) }
            let seen = await spy.calls
            precondition(seen.filter { $0 == .generate }.count == (mode == .remote || mode == .busy ? 0 : 1))
        }
        let slow = try Ollama(model: Ollama.tag, transport: Stub(.slow), memory: { UInt64.max })
        let task = Task { try await ModelRouter(provider: slow, localEnabled: true).run(request) }
        try await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        do { _ = try await task.value; fatalError() } catch ModelError.cancelled {}
        print("PASS resource gates, failures, strict responses, timeout and cancellation")
    }
}
