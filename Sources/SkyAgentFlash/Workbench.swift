import Foundation
import SkyAgentModels

/// Only a normalized description of the dedicated in-process workbench.
/// No arbitrary prompt, endpoint, pixels, transcript or filenames.
public struct WorkbenchQuery: Sendable {
    public enum Tag: String, Sendable, CaseIterable { case SEARCH, FILTER, DETAILS }
    public enum Intent: Sendable { case click, scroll(Int), sampleB(Bool), sampleA(Bool) }
    public let ticket: UUID
    let text: String
    let expected: String

    public init(ticket: UUID, layout: [Tag: (Int,Int)], target: Tag, intent: Intent,
                completed: Int) throws {
        guard let (x,y) = layout[target], (0...7).contains(completed),
              layout.values.allSatisfy({ (0..<320).contains($0.0) && (0..<160).contains($0.1) })
        else { throw ModelError.forbidden }
        self.ticket = ticket
        let rows = Tag.allCases.compactMap { tag -> String? in
            guard let point = layout[tag] else { return nil }
            return "\(tag.rawValue)=(\(point.0),\(point.1))"
        }.joined(separator: " ")
        var command = "Click " + target.rawValue
        var actions = "[\"click\",\(x),\(y)]"
        switch intent {
        case .click: break
        case .scroll(let lines):
            guard (1...8).contains(lines) else { throw ModelError.forbidden }
            command += ", then scroll \(lines) lines there"
            actions += ",[\"scroll\",\(x),\(y),\(lines)]"
        case .sampleA(let select), .sampleB(let select):
            guard target == .SEARCH else { throw ModelError.forbidden }
            let value: String
            if case .sampleA = intent { value = "A" } else { value = "B" }
            command += ", then type " + value
            actions += ",[\"type\",\"\(value)\"]"
            if select {
                command += ", then Shift+Right for 100 ms"
                actions += ",[\"shiftRight\",100]"
            }
        }
        expected = "{\"ticket\":\"\(ticket.uuidString)\",\"actions\":[\(actions)]}"
        text = """
        Synthetic memory board 320x160. Current centers: \(rows). Already verified steps: \(completed).
        Propose ONLY the next group: \(command). Copy the exact center integers.
        Allowed arrays: ["click",X,Y], ["scroll",X,Y,N], ["type","A" or "B"], ["shiftRight",100].
        Return only JSON in this order: {"ticket":"\(ticket.uuidString)","actions":[...]}.
        """
    }

    func body() throws -> Data {
        guard text.utf8.count <= 768 else { throw ModelError.budget }
        return try JSONSerialization.data(withJSONObject: ["model":"deepseek-flash",
            "messages":[["role":"user","content":text]], "thinking":["type":"disabled"],
            "response_format":["type":"json_object"], "max_tokens":128, "stream":false])
    }

    func accepts(_ reply: String) -> Bool {
        // Whitespace outside strings only. Reject duplicate keys, escapes, extra
        // commands, numeric aliases, substituted tickets and off-target points.
        guard reply.utf8.count <= 768 else { return false }
        var quoted = false
        let bytes = reply.utf8.filter { b in
            if b == 34 { quoted.toggle() }
            return quoted || ![9,10,13,32].contains(b)
        }
        return bytes.elementsEqual(expected.utf8)
    }
}

public struct WorkbenchApproval: Sendable {
    public let ticket: UUID
    public let x, y: Int
    public let tokens: Int
    public let estimateUSD: Double
}

private struct TransientInput: CredentialSource {
    let value: String
    func read() -> String { value }
}

/// One instance per explicit operator grant. The router additionally enforces
/// a one-attempt budget, cancellation and a synthetic observation scope.
public actor WorkbenchFlash: ModelProvider {
    public nonisolated let location = Location.cloud
    public nonisolated let capabilities: Set<Capability> = [.observation, .structured]
    public static let reserveUSD = 0.0005
    private let query: WorkbenchQuery
    private var transport: FlashTransport?
    private var approval: WorkbenchApproval?
    init(_ query: WorkbenchQuery, transport: FlashTransport) {
        self.query = query
        self.transport = transport
    }

    public static func propose(_ query: WorkbenchQuery, grant: UUID, credential: String) async throws -> WorkbenchApproval {
        guard grant == query.ticket, !credential.isEmpty else { throw ModelError.forbidden }
        let provider = WorkbenchFlash(query, transport: try Official(source: TransientInput(value: credential)))
        return try await provider.run()
    }

    func run() async throws -> WorkbenchApproval {
        let router = ModelRouter(provider: self, cloudEnabled: true, cloudFixture: .observation,
                                 budget: 1, timeoutMS: 1450, retries: 0)
        _ = try await router.run(ModelRequest(context: .observation))
        try Task.checkCancellation()
        guard let result = approval else { throw ModelError.invalidResponse }
        return result
    }

    public func send(_ request: ModelRequest) async throws -> Data {
        guard request.scope == .syntheticOnly, request.context.capability == .observation,
              request.goal == .describe, !request.cancelled, request.required.isSubset(of: capabilities),
              let transport = transport else { throw ModelError.forbidden }
        self.transport = nil
        guard Rates.peak.estimate(0, 1024, 128) <= Self.reserveUSD else { throw ModelError.budget }
        let payload = try query.body()
        try Task.checkCancellation()
        let bytes = try await transport.post(payload)
        try Task.checkCancellation()
        guard bytes.count <= 65536, let reply = try? JSONDecoder().decode(Envelope.self, from: bytes),
              reply.error == nil, ["deepseek-flash","deepseek-v4.1-flash","deepseek-v4.1-flash-1214"].contains(reply.model.lowercased()),
              reply.choices.count == 1, let choice = reply.choices.first, choice.index == 0,
              choice.finish_reason == "stop", choice.message.role == "assistant",
              choice.message.tool_calls == nil, choice.message.function_call == nil, choice.message.refusal == nil
        else { throw ModelError.invalidResponse }
        let usage = reply.usage
        let hits = try usage.validatedHits(limit: 128)
        let cost = Rates.peak.estimate(hits, usage.prompt_tokens - hits, usage.completion_tokens)
        guard usage.prompt_tokens <= 1024, cost <= Self.reserveUSD else { throw ModelError.budget }
        guard query.accepts(choice.message.content),
              let json = try JSONSerialization.jsonObject(with: Data(choice.message.content.utf8)) as? [String:Any],
              let actions = json["actions"] as? [[Any]], let click = actions.first, click.count == 3,
              let x = click[1] as? Int, let y = click[2] as? Int else { throw ModelError.invalidResponse }
        approval = WorkbenchApproval(ticket: query.ticket, x: x, y: y, tokens: usage.total_tokens, estimateUSD: cost)
        return try JSONEncoder().encode(ModelResponse(id: request.id, verdict: .described, confidence: 1, units: 1))
    }
}
