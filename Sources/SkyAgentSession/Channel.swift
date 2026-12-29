import Foundation

struct SessionPacket<Value> {
    let generation: UUID
    let value: Value
}

@MainActor protocol SessionTransport {
    func exchange(_ request: SessionPacket<Turn>) async throws -> SessionPacket<Receipt>
}

@MainActor struct InMemoryTransport: SessionTransport {
    let provider: SessionProvider
    func exchange(_ request: SessionPacket<Turn>) async throws -> SessionPacket<Receipt> {
        let receipt = try await provider.evaluate(request.value)
        return SessionPacket(generation: request.generation, value: receipt)
    }
}

/// Session owns the single worker and deadline. Transport exchanges never replay.
@MainActor final class SessionChannel {
    private let transport: SessionTransport
    private(set) var generation: UUID? = UUID()

    init(_ transport: SessionTransport) { self.transport = transport }

    func setOnline(_ online: Bool) {
        if online != (generation != nil) { generation = online ? UUID() : nil }
    }

    func exchange(_ turn: Turn, generation expected: UUID) async throws -> Receipt {
        try Task.checkCancellation()
        guard generation == expected else { throw SessionFailure.offline }
        let reply = try await transport.exchange(SessionPacket(generation: expected, value: turn))
        try Task.checkCancellation()
        guard generation == expected, reply.generation == expected,
              reply.value.turn == turn else { throw SessionFailure.invalid }
        return reply.value
    }
}
