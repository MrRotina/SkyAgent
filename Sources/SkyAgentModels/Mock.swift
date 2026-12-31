import Foundation

public struct MockProvider: ModelProvider {
    public let location: Location = .mock
    public let capabilities: Set<Capability> = [.text, .image, .observation, .structured]
    private let transport: MockTransport
    var observedChanges: Int?

    public init() { self.init(transport: MockTransport()) }
    public init(transport: MockTransport) { self.transport = transport }

    public func send(_ request: ModelRequest) async throws -> Data {
        guard request.scope == .syntheticOnly else { throw ModelError.forbidden }
        guard !request.cancelled, !Task.isCancelled else { throw ModelError.cancelled }
        guard request.required.isSubset(of: capabilities) else { throw ModelError.unsupported }
        return try await transport.reply(to: request, observedChanges: observedChanges)
    }
}

public actor MockTransport {
    public enum Step: Sendable {
        case success, malformed, fail(ModelError)
    }

    private let script: [Step]
    public private(set) var attempts = 0

    public init(script: [Step] = []) { self.script = script }

    fileprivate func reply(to request: ModelRequest, observedChanges: Int?) throws -> Data {
        guard !Task.isCancelled else { throw ModelError.cancelled }
        let step = attempts < script.count ? script[attempts] : .success
        attempts += 1
        switch step {
        case .fail(let error): throw error
        case .malformed: return Data("{}".utf8)
        case .success: break
        }

        let verdict: Verdict
        switch request.goal {
        case .reviewStep: throw ModelError.forbidden
        case .describe: verdict = .described
        case .detectChange:
            if let count = observedChanges {
                guard case .observation = request.context, (0...64).contains(count) else { throw ModelError.invalidResponse }
                verdict = count > 0 ? .changed : .unchanged
            } else { verdict = request.context.hasChange ? .changed : .unchanged }
        }
        return try JSONEncoder().encode(ModelResponse(id: request.id, verdict: verdict,
                                                      confidence: 1, units: 1))
    }
}

private extension Fixture {
    // Compare two fixed snapshots, without accepting external payloads.
    var hasChange: Bool {
        switch self {
        case .text:
            let snapshots = ("Synthetic panel ready", "Synthetic panel ready")
            return snapshots.0 != snapshots.1
        case .image:
            let before: [UInt8] = [0, 255, 255, 0] // 2 × 2 grayscale
            let after: [UInt8] = [0, 255, 255, 255]
            return before != after
        case .observation:
            let before = (regions: 2, sensitive: 1)
            let after = (regions: 3, sensitive: 1)
            return before != after
        }
    }
}
