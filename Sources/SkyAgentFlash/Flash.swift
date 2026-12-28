import Foundation
import SkyAgentModels

// USD per million tokens. Explicit snapshots avoid timezone and holiday guesses.
struct Rates: Sendable {
    let hit, miss, output: Double
    static let peak = Rates(hit: 0.006, miss: 0.30, output: 1.20)
    static let offPeak = Rates(hit: 0.003, miss: 0.15, output: 0.60)
    func estimate(_ hits: Int, _ misses: Int, _ completion: Int) -> Double {
        (Double(hits) * hit + Double(misses) * miss + Double(completion) * output) / 1_000_000
    }
}

struct Tokens: Decodable, Sendable {
    let prompt_tokens, completion_tokens, total_tokens: Int
    let prompt_cache_hit_tokens, prompt_cache_miss_tokens: Int?
    func validatedHits() throws -> Int {
        guard (1...1_000_000).contains(prompt_tokens), (1...48).contains(completion_tokens),
              total_tokens == prompt_tokens + completion_tokens else { throw ModelError.invalidResponse }
        let misses = prompt_cache_miss_tokens ?? prompt_tokens
        guard (0...prompt_tokens).contains(misses) else { throw ModelError.invalidResponse }
        let hits = prompt_cache_hit_tokens ?? (prompt_tokens - misses)
        guard (0...prompt_tokens).contains(hits),
              prompt_cache_miss_tokens == nil || hits == prompt_tokens - misses else { throw ModelError.invalidResponse }
        return hits
    }
}

private struct Envelope: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let role, content: String
            let tool_calls, function_call, refusal: String?
        }
        let message: Message
        let finish_reason: String
        let index: Int
    }
    let choices: [Choice]
    let usage: Tokens
    let model: String
    let error: String?
}

actor Flash: ModelProvider {
    nonisolated let location = Location.cloud
    nonisolated let capabilities: Set<Capability> = [.image, .observation, .structured]
    let transport: FlashTransport
    let consent: Capability?
    let rates: Rates
    let budgetUSD: Double
    private(set) var calls = 0
    private(set) var usage: Tokens?
    private(set) var estimateUSD: Double?

    init(transport: FlashTransport, consent: Capability? = nil, rates: Rates = .peak, budgetUSD: Double = 0.0004) {
        self.transport = transport
        self.consent = consent
        self.rates = rates
        self.budgetUSD = budgetUSD
    }

    static func payload(_ fixture: Fixture) throws -> Data {
        let instruction = "Give the left and right colors as JSON with only keys left and right. Use lowercase red, blue, green, yellow, black or white."
        var blocks: [[String: Any]] = []
        switch fixture {
        case .image:
            blocks.append(["type": "text", "text": instruction])
            let url = "data:image/png;base64," + (try Pattern.fixture()).base64EncodedString()
            blocks.append(["type": "image_url", "image_url": ["url": url]])
        case .observation:
            blocks.append(["type": "text", "text": instruction + " Synthetic tiles: left red, right blue."])
        default: throw ModelError.unsupported
        }
        let body: [String: Any] = ["model": "deepseek-flash", "messages": [["role": "user", "content": blocks]],
            "thinking": ["type": "disabled"], "response_format": ["type": "json_object"],
            "stream": false, "max_tokens": 48]
        return try JSONSerialization.data(withJSONObject: body)
    }

    func send(_ request: ModelRequest) async throws -> Data {
        guard request.scope == .syntheticOnly, consent == request.context.capability,
              request.goal == .describe, request.required.isSubset(of: capabilities) else { throw ModelError.forbidden }
        guard !request.cancelled else { throw ModelError.cancelled }
        guard calls == 0, [rates.hit, rates.miss, rates.output, budgetUSD].allSatisfy({ $0.isFinite && $0 > 0 }),
              rates.hit <= rates.miss, rates.estimate(0, 1024, 48) <= budgetUSD else { throw ModelError.budget }
        let payload = try Self.payload(request.context)
        try Task.checkCancellation()
        calls += 1
        let data = try await transport.post(payload)
        try Task.checkCancellation()
        guard data.count <= 65536, let reply = try? JSONDecoder().decode(Envelope.self, from: data),
              reply.error == nil, ["deepseek-flash", "deepseek-v4.1-flash", "deepseek-v4.1-flash-1214"].contains(reply.model.lowercased())
        else { throw ModelError.invalidResponse }
        let hits = try reply.usage.validatedHits()
        usage = reply.usage
        let cost = rates.estimate(hits, reply.usage.prompt_tokens - hits, reply.usage.completion_tokens)
        estimateUSD = cost
        guard cost <= budgetUSD else { throw ModelError.budget }
        guard reply.choices.count == 1, let choice = reply.choices.first, choice.index == 0,
              choice.finish_reason == "stop", choice.message.role == "assistant",
              choice.message.tool_calls == nil, choice.message.function_call == nil, choice.message.refusal == nil
        else { throw ModelError.invalidResponse }
        // A closed two-member grammar rejects duplicate keys, escaped aliases and trailing prose.
        let text = choice.message.content
        let pattern = #"\A[ \r\n\t]*\{\s*"(left|right)"\s*:\s*"(red|blue|green|yellow|black|white)"\s*,\s*"(left|right)"\s*:\s*"(red|blue|green|yellow|black|white)"\s*\}\s*\z"#
        guard text.utf8.count <= 256, text.range(of: pattern, options: .regularExpression) != nil,
              let colors = try? JSONDecoder().decode([String:String].self, from: Data(text.utf8)),
              colors.count == 2 else { throw ModelError.invalidResponse }
        // Deterministic fixture score, never a model-reported probability.
        let exact = colors == ["left":"red", "right":"blue"]
        return try JSONEncoder().encode(ModelResponse(id: request.id, verdict: .described,
                                                       confidence: exact ? 1 : 0, units: 1))
    }
}
