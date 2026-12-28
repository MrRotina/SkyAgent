import Foundation
import SkyAgentModels

private enum Fault: Error { case failed(String) }

private func check(_ condition: Bool, _ label: String) throws {
    if !condition { throw Fault.failed(label) }
}

private func expect(_ expected: ModelError, _ operation: () async throws -> ModelResponse) async throws {
    do {
        _ = try await operation()
        throw Fault.failed("unexpected success for \(expected)")
    } catch let error as ModelError {
        try check(error == expected, "expected \(expected), received \(error)")
    }
}

private actor Spy: ModelProvider {
    nonisolated let location: Location
    nonisolated let capabilities: Set<Capability>
    enum Mode { case slow, action, malformed, transient }
    let mode: Mode
    private(set) var calls = 0

    init(_ mode: Mode = .malformed, location: Location = .mock,
         capabilities: Set<Capability> = [.structured, .text]) {
        self.location = location
        self.capabilities = capabilities
        self.mode = mode
    }

    func send(_ request: ModelRequest) async throws -> Data {
        calls += 1
        switch mode {
        case .slow:
            try await Task.sleep(nanoseconds: 3_000_000_000)
            throw ModelError.transient
        case .transient: throw ModelError.transient
        case .malformed: return Data("{".utf8)
        case .action:
            let response = ModelResponse(id: request.id, verdict: .described, confidence: 0.9, units: 1)
            var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(response)) as! [String: Any]
            object["action"] = "unexpected"
            return try JSONSerialization.data(withJSONObject: object)
        }
    }
}

private func fixtures() async throws {
    let router = ModelRouter()
    let cases: [(Fixture, Verdict)] = [(.text, .unchanged), (.image, .changed), (.observation, .changed)]
    for (fixture, verdict) in cases {
        let request = ModelRequest(goal: .detectChange, context: fixture)
        let result = try await router.run(request)
        try check(result.id == request.id && result.verdict == verdict && result.units == 1 &&
                  (0...1).contains(result.confidence), "fixture response")
    }
    let usage = await router.usage()
    try check(usage.requests == 3 && usage.successes == 3 && usage.attempts == 3 &&
              usage.units == 3 && usage.remaining == 5 && usage.retries == 0, "fixture accounting")
}

private func gates() async throws {
    for location in [Location.local, .cloud] {
        for enabled in [false, true] {
            let spy = Spy(location: location)
            let router = ModelRouter(provider: spy, cloudEnabled: enabled)
            try await expect(.forbidden) { try await router.run(ModelRequest()) }
            try check(await spy.calls == 0, "location gate")
        }
    }
    let spy = Spy()
    let router = ModelRouter(provider: spy)
    try await expect(.forbidden) { try await router.run(ModelRequest(scope: .denied)) }
    try await expect(.unsupported) { try await router.run(ModelRequest(required: [.video])) }
    try await expect(.unsupported) { try await router.run(ModelRequest(context: .image)) }
    try await expect(.cancelled) { try await router.run(ModelRequest(cancelled: true)) }
    try check(await spy.calls == 0, "preflight gate")
    try check(await router.usage().units == 0, "no preflight charge")
    for mode in [Spy.Mode.malformed, .action] {
        let invalid = Spy(mode)
        let validator = ModelRouter(provider: invalid)
        try await expect(.invalidResponse) { try await validator.run(ModelRequest()) }
        try check(await invalid.calls == 1, "invalid output never retried")
    }
}

private func limits() async throws {
    let transport = MockTransport(script: [.fail(.transient), .success])
    let router = ModelRouter(provider: MockProvider(transport: transport), budget: 2)
    let result = try await router.run(ModelRequest())
    try check(result.verdict == .described, "retry recovered")
    try await expect(.budget) { try await router.run(ModelRequest()) }
    let usage = await router.usage()
    try check(usage.attempts == 2 && usage.retries == 1 && usage.successes == 1 &&
              usage.units == 2 && usage.remaining == 0, "retry accounting")
    try check(await transport.attempts == 2, "no overrun")
    for (limit, count) in [(-1, 1), (99, 3)] {
        let failing = Spy(.transient)
        let bounded = ModelRouter(provider: failing, retries: limit)
        try await expect(.transient) { try await bounded.run(ModelRequest()) }
        try check(await failing.calls == count, "bounded retries")
    }
}

private func lifecycle() async throws {
    let timed = ModelRouter(provider: Spy(.slow), timeoutMS: 40, retries: 0)
    try await expect(.timeout) { try await timed.run(ModelRequest()) }
    let slow = Spy(.slow)
    let router = ModelRouter(provider: slow, budget: 2, timeoutMS: 2000)
    let first = Task { try await router.run(ModelRequest()) }
    defer { first.cancel() }
    for _ in 0..<100 {
        if await slow.calls > 0 { break }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
    try check(await slow.calls == 1, "first request started")
    try await expect(.busy) { try await router.run(ModelRequest()) }
    first.cancel()
    try await expect(.cancelled) { try await first.value }
    let usage = await router.usage()
    try check(usage.units == 1 && usage.remaining == 1 && usage.successes == 0, "busy and cancellation")
    try check(await slow.calls == 1, "single in-flight attempt")
}

@main
struct ModelChecks {
    static func main() async throws {
        try await fixtures()
        print("PASS synthetic fixtures")
        try await gates()
        print("PASS offline gates and strict output")
        try await limits()
        print("PASS retry limits and budget")
        try await lifecycle()
        print("PASS timeout, cancellation and concurrency")
        try await adversarial()
        try await lateResult()
        print("PASS schema mutations, negative budget and late completion")
    }
}

private struct WireFixture: ModelProvider {
    let location: Location = .mock
    let capabilities: Set<Capability> = [.structured, .text]
    let body: String
    func send(_ request: ModelRequest) async throws -> Data {
        Data(body.replacingOccurrences(of: "REQUEST", with: request.id.uuidString).utf8)
    }
}

private func adversarial() async throws {
    let valid = #"{"id":"REQUEST","verdict":"described","confidence":0.75,"units":1}"#
    let mutations = [
        ("REQUEST", UUID().uuidString), ("described", "changed"), ("0.75", "true"),
        ("0.75", "1.2"), ("0.75", "-1"), ("0.75", "1e400"), ("0.75", #""0.75""#),
        ("0.75", #"1,"confidence":0"#), (":1}", ":0}"), (":1}", ":1.0}"),
        (":1}", ":true}"), ("}", "}" + String(repeating: " ", count: 4096))
    ]
    for (from, to) in mutations {
        let wire = WireFixture(body: valid.replacingOccurrences(of: from, with: to))
        let router = ModelRouter(provider: wire)
        try await expect(.invalidResponse) { try await router.run(ModelRequest()) }
        try check(await router.usage().attempts == 1, "schema failure retry")
    }
    let zero = ModelRouter(budget: -1)
    try await expect(.budget) { try await zero.run(ModelRequest()) }
    try check(await zero.usage().attempts == 0, "negative budget")
}

// Simulate a provider that does not observe cancellation until explicitly released.
private actor LateProvider: ModelProvider {
    nonisolated let location: Location = .mock
    nonisolated let capabilities: Set<Capability> = [.structured, .text]
    private var pending: CheckedContinuation<Void, Never>?
    func release() {
        pending?.resume()
        pending = nil
    }
    func send(_ request: ModelRequest) async throws -> Data {
        await withCheckedContinuation { pending = $0 }
        return try JSONEncoder().encode(ModelResponse(id: request.id, verdict: .described, confidence: 1, units: 1))
    }
}

private func lateResult() async throws {
    let adapter = LateProvider()
    let router = ModelRouter(provider: adapter, timeoutMS: 100)
    try await expect(.timeout) { try await router.run(ModelRequest()) }
    try await expect(.busy) { try await router.run(ModelRequest()) }
    await adapter.release()
    try await Task.sleep(nanoseconds: 50_000_000)
    let totals = await router.usage()
    try check(totals.successes == 0 && totals.attempts == 1, "late result discarded")
}
