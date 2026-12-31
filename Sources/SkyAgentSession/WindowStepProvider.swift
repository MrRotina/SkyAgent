import Foundation
import SkyAgentModels
#if canImport(SkyAgentActions)
import SkyAgentActions
#endif

/// Provider contract for a single named-window memory action. Only the host
/// chooses a provider. It receives neither a credential nor an approval token.
public protocol WindowStepProvider: ModelProvider {
    func decide(_ offer: WindowStepOffer) async throws -> Data
}

extension WindowStepProvider {
    public func send(_ request: ModelRequest) async throws -> Data {
        guard case .localReview(let task) = request.scope, location == .local || location == .mock,
              let bytes = request.localOffer, bytes.count <= 4096,
              let offer = try? JSONDecoder().decode(WindowStepOffer.self, from: bytes),
              offer.scope == "memory-v1", offer.task == task, offer.allowed.contains(offer.tool)
        else { throw ModelError.forbidden }
        return try await decide(offer)
    }
}

public struct WindowStepOffer: Codable, Sendable, Equatable {
    public struct Verified: Codable, Sendable, Equatable {
        public let revision: UInt64
        public let observation: Int
        public let target, tool: String
    }
    public enum Decision: String, Codable, Sendable { case propose, observe, stop }

    public let scope: String
    public let task, generation: UUID
    public let ticket, source, frame: UUID
    public let observation: Int
    public let captured: Date
    public let target, tool: String
    public let allowed: [String]
    public let x, y: Int
    public let lines, milliseconds: Int?
    public let sample: String?
    public let verified: [Verified]

    /// Canonical bytes bind every argument and all verified progress to this
    /// offer. Model output cannot add an action or mint a new capability.
    private struct Reply: Codable {
        let offer: WindowStepOffer
        let decision: Decision
    }
    public func reply(_ decision: Decision) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Reply(offer: self, decision: decision))
    }
    func validate(_ bytes: Data) -> Decision? {
        guard bytes.count <= 4096, let result = try? JSONDecoder().decode(Reply.self, from: bytes),
              (try? reply(result.decision)) == bytes else { return nil }
        return result.decision
    }

    init?(task: UUID, generation: UUID, plan: WorkspacePlan, reading: WorkspaceReading, step: BoardTask.ReviewedStep,
          allowed: Set<ReviewedTool>, verified: [Verified]) {
        guard plan.goal.label.isSlot, plan.matches(reading), reading.window != nil,
              step.allowed(by: allowed), verified.count < 8,
              verified.enumerated().allSatisfy({ $0.element.revision == UInt64($0.offset + 1) }),
              (verified.last?.observation ?? 0) <= reading.sequence else { return nil }
        scope = "memory-v1"
        self.task = task
        self.generation = generation
        ticket = UUID()
        source = reading.source
        frame = UUID()
        observation = reading.sequence
        captured = reading.timestamp
        target = plan.goal.label.rawValue
        tool = step.tool.rawValue
        self.allowed = allowed.intersection(ReviewedTool.memory).map { $0.rawValue }.sorted()
        x = plan.x
        y = plan.y
        if case let .scroll(_,_,count) = step { lines = count } else { lines = nil }
        if case let .shiftRight(duration) = step { milliseconds = duration } else { milliseconds = nil }
        if case let .sample(text) = step { sample = text } else { sample = nil }
        self.verified = verified
    }
}

/// Deterministic local policy. No model network endpoint or system execution.
public struct LocalWindowStepProvider: WindowStepProvider {
    public init() {}
    public let location = Location.local
    public let capabilities: Set<Capability> = [.structured, .observation]
    public func decide(_ offer: WindowStepOffer) async throws -> Data {
        try Task.checkCancellation()
        guard offer.scope == "memory-v1", offer.allowed.contains(offer.tool),
              (0..<320).contains(offer.x), (0..<160).contains(offer.y) else { return try offer.reply(.stop) }
        return try offer.reply(.propose)
    }
}

/// One router per Home task. Pausing invalidates the decision generation,
/// never the task budget. No credential, image or network fallback.
struct WindowPlanningSession {
    let task: UUID
    let limit: Int
    let router: ModelRouter
    let location: Location
    let modelName: String?

    init(task: UUID, provider: ModelProvider, budget: Int, timeoutMS: Int = 1500) {
        self.task = task
        location = provider.location
        modelName = (provider as? OllamaWindow)?.model
        limit = min(12, max(0, budget))
        router = ModelRouter(provider: provider, budget: limit, timeoutMS: min(1500, timeoutMS),
                             retries: 0, localTask: task)
    }

    func resolve(_ offer: WindowStepOffer) async throws -> WindowStepOffer.Decision {
        guard offer.task == task else { throw ModelError.forbidden }
        let request = ModelRequest(reviewing: try JSONEncoder().encode(offer), task: task)
        return try await router.review(request) { bytes in
            guard let decision = offer.validate(bytes) else { throw ModelError.invalidResponse }
            return decision
        }
    }
}
