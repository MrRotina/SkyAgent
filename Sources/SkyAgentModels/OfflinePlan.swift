import Foundation

/// Closed mock-only planning contract. No free text, caller-supplied payload or cloud adapter.
public struct OfflinePlan: Sendable {
    public enum Intent: String, Sendable { case inspect, compare, mark }
    public enum Operation: String, Sendable { case sample, classify, compare, mark, summarize }
    public let ticket: UUID
    public let intent: Intent
    public let observation: Verdict
    public let operations: [Operation]

    public init(ticket: UUID, intent: Intent, observation: Verdict, operations: [Operation]) {
        self.ticket = ticket
        self.intent = intent
        self.observation = observation
        self.operations = operations
    }
}

extension MockProvider {
    public func propose(ticket: UUID, intent: OfflinePlan.Intent, rounds: Int) async throws -> OfflinePlan {
        guard (1...10).contains(rounds), intent != .mark || rounds == 1 else { throw ModelError.forbidden }
        let router = ModelRouter(provider: self, cloudEnabled: false, budget: 1, timeoutMS: 500, retries: 0)
        let request = ModelRequest(goal: intent == .compare ? .detectChange : .describe,
                                   context: .observation, scope: .syntheticOnly)
        let result = try await router.run(request)
        try Task.checkCancellation()
        guard result.confidence == 1 else { throw ModelError.invalidResponse }
        let operation: OfflinePlan.Operation
        switch (intent, result.verdict) {
        case (.inspect, .described): operation = .classify
        case (.compare, .changed): operation = .compare
        case (.mark, .described): operation = .mark
        default: throw ModelError.invalidResponse
        }
        var operations: [OfflinePlan.Operation] = []
        for _ in 0..<rounds { operations += [.sample, operation] }
        operations.append(.summarize)
        return OfflinePlan(ticket: ticket, intent: intent, observation: result.verdict, operations: operations)
    }
}
