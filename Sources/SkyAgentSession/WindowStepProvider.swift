import Foundation
import SkyAgentModels
#if canImport(SkyAgentActions)
import SkyAgentActions
#endif

/// Provider contract for a single named-window memory action. Only the host
/// chooses a provider. It receives neither a credential nor an approval token.
public protocol WindowStepProvider: Sendable {
    var location: Location { get }
    var capabilities: Set<Capability> { get }
    func decide(_ offer: WindowStepOffer) async throws -> Data
}

public struct WindowStepOffer: Codable, Sendable, Equatable {
    public struct Verified: Codable, Sendable, Equatable {
        public let revision: UInt64
        public let observation: Int
        public let target, tool: String
    }
    public enum Decision: String, Codable, Sendable { case propose, observe, stop }

    public let scope: String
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

    init?(plan: WorkspacePlan, reading: WorkspaceReading, step: BoardTask.ReviewedStep,
          allowed: Set<ReviewedTool>, verified: [Verified]) {
        guard plan.goal.label.isSlot, plan.matches(reading), reading.window != nil,
              step.allowed(by: allowed), verified.count < 8,
              verified.enumerated().allSatisfy({ $0.element.revision == UInt64($0.offset + 1) }),
              (verified.last?.observation ?? 0) <= reading.sequence else { return nil }
        scope = "memory-v1"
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
        try evaluate(offer)
    }
    func evaluate(_ offer: WindowStepOffer) throws -> Data {
        try Task.checkCancellation()
        guard offer.scope == "memory-v1", offer.allowed.contains(offer.tool),
              (0..<320).contains(offer.x), (0..<160).contains(offer.y) else { return try offer.reply(.stop) }
        return try offer.reply(.propose)
    }
}

/// A cancelled, noncooperative provider cannot accumulate detached jobs.
actor WindowStepSlot {
    private var busy = false
    func resolve(_ offer: WindowStepOffer, using provider: WindowStepProvider) async -> WindowStepOffer.Decision? {
        guard !busy, !Task.isCancelled, provider.location == .local || provider.location == .mock,
              provider.capabilities.isSuperset(of: [.observation, .structured]) else { return nil }
        busy = true
        defer { busy = false }
        guard let data = try? await provider.decide(offer), !Task.isCancelled else { return nil }
        return offer.validate(data)
    }
}
