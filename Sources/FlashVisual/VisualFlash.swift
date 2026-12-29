import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

/// One immutable synthetic request, no user-supplied files, tasks or endpoints.
actor VisualFlash: ModelProvider {
    nonisolated let location = Location.cloud
    nonisolated let capabilities: Set<Capability> = [.image, .structured]
    private let transport: FlashTransport
    nonisolated let ticket: UUID
    private let input: VisualRequest
    private let budget: Double
    private(set) var calls = 0
    private(set) var usage: Tokens?
    private(set) var estimate: Double?
    private(set) var suggestion: Data?

    init(_ transport: FlashTransport, input: VisualRequest, budget: Double = 0.0005) {
        self.transport = transport
        self.ticket = input.ticket
        self.input = input
        self.budget = budget
    }

    static func payload(_ input: VisualRequest) throws -> Data {
        guard input.task == "visual blue 3 B" else { throw ModelError.forbidden }
        let png = NSMutableData()
        let rgba = input.frame.pixels.flatMap { pixel -> [UInt8] in
            switch pixel {
            case 1: return [255,0,0,255]
            case 2: return [0,0,255,255]
            default: return [255,255,255,255]
            }
        }
        guard let source = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: 320, height: 160, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 1280, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let target = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)
        else { throw ModelError.unsupported }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw ModelError.unsupported }
        let prompt = """
        Synthetic memory board only. Find the center of the blue square in the image.
        Use integer pixel coordinates X,Y in the ORIGINAL 320 by 160 raster, origin top left.
        Propose click there, scroll down 3 lines there, type B, then Shift+Right for 100 ms.
        Return exactly this JSON shape and key order, replacing both X,Y pairs with the same integers:
        {"ticket":"\(input.ticket.uuidString)","actions":[["click",X,Y],["scroll",X,Y,3],["type","B"],["shiftRight",100]]}
        """
        let content: [[String:Any]] = [["type":"text","text":prompt],
            ["type":"image_url","image_url":["url":"data:image/png;base64," + (png as Data).base64EncodedString()]]]
        return try JSONSerialization.data(withJSONObject: ["model":"deepseek-flash",
            "messages":[["role":"user","content":content]], "thinking":["type":"disabled"],
            "response_format":["type":"json_object"], "max_tokens":128, "stream":false])
    }

    static func parse(_ text: String, input: VisualRequest) throws -> Data {
        // Closed grammar: no aliases, duplicate keys, prose, floats or embedded commands.
        let pattern = #"\A\s*\{\s*"ticket"\s*:\s*""# + input.ticket.uuidString +
            #""\s*,\s*"actions"\s*:\s*\[\s*\[\s*"click"\s*,\s*(0|[1-9][0-9]{0,2})\s*,\s*(0|[1-9][0-9]{0,2})\s*\]\s*,\s*\[\s*"scroll"\s*,\s*\1\s*,\s*\2\s*,\s*3\s*\]\s*,\s*\[\s*"type"\s*,\s*"B"\s*\]\s*,\s*\[\s*"shiftRight"\s*,\s*100\s*\]\s*\]\s*\}\s*\z"#
        guard text.utf8.count <= 512,
              (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil,
              let match = try NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let xr = Range(match.range(at: 1), in: text), let yr = Range(match.range(at: 2), in: text),
              let x = Int(text[xr]), let y = Int(text[yr]), x < 320, y < 160,
              input.frame.pixels[y * 320 + x] == input.color else { throw ModelError.invalidResponse }
        return try VisualProposal(scope: "memory-v1", ticket: input.ticket, source: input.frame.source,
            frame: input.frame.id, commands: [.init(op:"click", x:x, y:y), .init(op:"scroll", x:x, y:y, lines:3),
            .init(op:"type", text:"B"), .init(op:"shiftRight", ms:100)]).canonical()
    }

    func send(_ request: ModelRequest) async throws -> Data {
        guard request.context.capability == .image, request.scope == .syntheticOnly,
              request.goal == .describe, !request.cancelled else { throw ModelError.forbidden }
        guard calls == 0, budget.isFinite, budget <= 0.0005,
              Rates.peak.estimate(0,1024,128) <= budget else { throw ModelError.budget }
        let body = try Self.payload(input)
        try Task.checkCancellation()
        guard (0...10).contains(ProcessInfo.processInfo.systemUptime - input.frame.time) else { throw ModelError.timeout }
        calls += 1
        let bytes = try await transport.post(body)
        try Task.checkCancellation()
        guard bytes.count <= 65536, let reply = try? JSONDecoder().decode(Envelope.self, from: bytes),
              reply.error == nil, ["deepseek-flash","deepseek-v4.1-flash","deepseek-v4.1-flash-1214"].contains(reply.model.lowercased())
        else { throw ModelError.invalidResponse }
        let u = reply.usage
        let hits = try u.validatedHits(limit: 128)
        let cost = Rates.peak.estimate(hits, u.prompt_tokens - hits, u.completion_tokens)
        usage = u
        estimate = cost
        guard cost <= budget else { throw ModelError.budget }
        guard reply.choices.count == 1, let choice = reply.choices.first,
              choice.finish_reason == "stop", choice.index == 0, choice.message.role == "assistant",
              choice.message.tool_calls == nil, choice.message.function_call == nil, choice.message.refusal == nil
        else { throw ModelError.invalidResponse }
        suggestion = try Self.parse(choice.message.content, input: input)
        return try JSONEncoder().encode(ModelResponse(id: request.id, verdict: .described, confidence: 1, units: 1))
    }
}

@discardableResult @MainActor func requestReview(_ provider: VisualFlash, input: VisualRequest, board: BoardTask,
                              deadline: Int = 8000, current: (() -> (UUID, UUID)?)? = nil,
                              clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) async throws -> ProposalReview {
    guard provider.ticket == input.ticket, input.frame.source == board.boardID, board.phase == .idle else { throw ModelError.forbidden }
    let binding = current ?? { (input.frame.source, input.frame.id) }
    guard !Task.isCancelled, let (source, frame) = binding(),
          source == input.frame.source, frame == input.frame.id else { throw ModelError.forbidden }
    let router = ModelRouter(provider: provider, cloudEnabled: true, cloudFixture: .image,
                             budget: 1, timeoutMS: deadline, retries: 0)
    _ = try await router.run(ModelRequest(context: .image))
    guard let data = await provider.suggestion, !Task.isCancelled,
          let review = ProposalReview(data, request: input, board: board,
                                      current: binding, clock: clock)
    else { throw ModelError.invalidResponse }
    return review
}
