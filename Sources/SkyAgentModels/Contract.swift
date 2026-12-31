import Foundation

public enum Capability: String, Codable, Sendable, CaseIterable {
    case text, image, observation, structured, video
}
public enum Location: String, Sendable { case mock, local, cloud }
public enum Scope: Sendable, Equatable { case syntheticOnly, denied, confirmedWindow(UUID), localReview(UUID) }
public enum Goal: String, Sendable { case describe, detectChange, reviewStep }
public enum Fixture: Sendable {
    case text, image, observation
    public var capability: Capability {
        switch self {
        case .text: return .text
        case .image: return .image
        case .observation: return .observation
        }
    }
}
public struct ModelRequest: Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let goal: Goal
    public let context: Fixture
    public let scope: Scope
    public let required: Set<Capability>
    /// Only present on the local review route. Never a cloud fixture or a grant.
    public let localOffer: Data?
    public let cancelled: Bool
    public init(reviewing offer: Data, task: UUID) {
        self.localOffer = offer
        self.scope = .localReview(task)
        self.goal = .reviewStep
        self.context = .observation
        self.required = [.observation, .structured]
        self.cancelled = false
    }
    public init(goal: Goal = .describe, context: Fixture = .text,
                scope: Scope = .syntheticOnly, required: Set<Capability> = [], cancelled: Bool = false) {
        self.localOffer = nil
        self.goal = goal
        self.context = context
        self.scope = scope
        self.required = required.union([context.capability, .structured])
        self.cancelled = cancelled
    }
}
public enum ModelError: Error, Equatable, Sendable {
    case missingCredential, authentication, rateLimited, server, transport, redirected, httpFailure
    case forbidden, unsupported, invalidResponse, transient, timeout, budget, cancelled, busy
}
public enum Verdict: String, Codable, Sendable { case described, changed, unchanged }
public struct ModelResponse: Codable, Sendable {
    public let id: UUID
    public let verdict: Verdict
    public let confidence: Double
    public let units: Int
    public init(id: UUID, verdict: Verdict, confidence: Double, units: Int) {
        self.id = id
        self.verdict = verdict
        self.confidence = confidence
        self.units = units
    }
}
public protocol ModelProvider: Sendable {
    var location: Location { get }
    var capabilities: Set<Capability> { get }
    func send(_ request: ModelRequest) async throws -> Data
}
