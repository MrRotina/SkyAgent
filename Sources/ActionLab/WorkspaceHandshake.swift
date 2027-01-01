import Foundation
import CryptoKit

/// Fixed capability bits for protocol v1. These describe command shapes, not
/// a permission. The ordinary host capability set is still empty.
private enum WorkspaceWireTools {
    static let known: UInt8 = 0x0F
    static func mask(_ tools: Set<ReviewedTool>) -> UInt8 {
        tools.reduce(0) { value, tool in
            switch tool {
            case .click: return value | 0x01
            case .scroll: return value | 0x02
            case .type: return value | 0x04
            case .shiftRight: return value | 0x08
            }
        }
    }
    static func decode(_ bits: UInt8) -> Set<ReviewedTool>? {
        guard bits & ~known == 0 else { return nil }
        var result = Set<ReviewedTool>()
        if bits & 0x01 != 0 { result.insert(.click) }
        if bits & 0x02 != 0 { result.insert(.scroll) }
        if bits & 0x04 != 0 { result.insert(.type) }
        if bits & 0x08 != 0 { result.insert(.shiftRight) }
        return result
    }
}

private let emptyUUID = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))

/// Opaque connection epoch and host session, fresh per trusted handshake.
/// Times are kept locally by the verifier, not accepted from a message.
struct WorkspaceHandshakeChallenge: Equatable {
    let connection: UUID
    let hostSession: UUID
    let nonce = UUID()
    let requested: Set<ReviewedTool>
}

/// Peer measurement independently obtained by a trusted future host adapter.
/// A caller must not manufacture this from a hello or model response. This
/// type does not perform operating system code identity verification.
struct WorkspaceObservedPeer {
    let connection: UUID
    let endpointSession: UUID
    let artifactDigest: Data
    /// Independent host monotonic measurement, never a timestamp from the peer.
    let measuredAt: TimeInterval
}

/// Fixed binary message carrying a challenge echo, endpoint instance,
/// declared artifact digest and capability subset. The digest declaration
/// is *not* an attestation of the executable running on the peer.
struct WorkspaceHelloPayload: Equatable {
    let connection, hostSession, nonce, endpointSession: UUID
    let artifactDigest: Data
    let requested, offered: Set<ReviewedTool>

    private static let prefix = Array("SkyAgent.WorkspaceHello".utf8)
    private static let version: UInt8 = 1
    static let unsignedSize = prefix.count + 1 + 16 * 4 + 32 + 2
    static let packetSize = unsignedSize + 64

    private var valid: Bool {
        [connection, hostSession, nonce, endpointSession].allSatisfy { $0 != emptyUUID } &&
        Set([connection, hostSession, nonce, endpointSession]).count == 4 &&
        artifactDigest.count == 32 && artifactDigest.contains { $0 != 0 } &&
        offered.isSubset(of: requested)
    }

    private static func append(_ uuid: UUID, to bytes: inout Data) {
        var raw = uuid.uuid
        withUnsafeBytes(of: &raw) { bytes.append(contentsOf: $0) }
    }
    private static func uuid(_ bytes: [UInt8], at i: Int) -> UUID {
        UUID(uuid: (bytes[i],bytes[i+1],bytes[i+2],bytes[i+3],bytes[i+4],bytes[i+5],bytes[i+6],bytes[i+7],
                    bytes[i+8],bytes[i+9],bytes[i+10],bytes[i+11],bytes[i+12],bytes[i+13],bytes[i+14],bytes[i+15]))
    }

    /// Signature input is unambiguous, domain-separated and fixed length.
    /// No untrusted JSON, paths, commands, clock values or free-form text.
    func signingBytes() -> Data? {
        guard valid else { return nil }
        var bytes = Data(Self.prefix)
        bytes.append(Self.version)
        for uuid in [connection, hostSession, nonce, endpointSession] { Self.append(uuid, to: &bytes) }
        bytes.append(artifactDigest)
        bytes.append(WorkspaceWireTools.mask(requested))
        bytes.append(WorkspaceWireTools.mask(offered))
        return bytes
    }

    static func decode(_ packet: Data) -> (WorkspaceHelloPayload, Data)? {
        guard packet.count == packetSize else { return nil }
        let bytes = Array(packet), n = prefix.count
        guard bytes.prefix(n).elementsEqual(prefix), bytes[n] == version else { return nil }
        let i = n + 1
        let digest = Data(bytes[(i+64)..<(i+96)])
        guard let requested = WorkspaceWireTools.decode(bytes[i+96]),
              let offered = WorkspaceWireTools.decode(bytes[i+97]) else { return nil }
        let payload = WorkspaceHelloPayload(connection: uuid(bytes,at:i), hostSession: uuid(bytes,at:i+16),
            nonce: uuid(bytes,at:i+32), endpointSession: uuid(bytes,at:i+48), artifactDigest: digest,
            requested: requested, offered: offered)
        guard payload.valid, let canonical = payload.signingBytes(),
              canonical == Data(bytes.prefix(unsignedSize)) else { return nil }
        return (payload, Data(bytes.suffix(64)))
    }
}

/// Facts established by this offline protocol check only. This does not
/// create a WorkspacePort, native permission, per-action grant or active route.
@MainActor final class WorkspaceHandshakeResult {
    let connection, hostSession, endpointSession: UUID
    let verifiedHelloDigest, verifiedEndpointKeyDigest, verifiedArtifactDigest: Data
    let verifiedAt: TimeInterval
    let mutuallySupportedShapes: Set<ReviewedTool>
    private var hostProofClaimed = false

    // The result is a reference, not a copyable proof token: one verified
    // hello may reserve only one host signature continuation.
    func claimHostProof() -> Bool {
        guard !hostProofClaimed else { return false }
        hostProofClaimed = true
        return true
    }

    fileprivate init(connection: UUID, hostSession: UUID, endpointSession: UUID, verifiedHelloDigest: Data,
                     verifiedEndpointKeyDigest: Data, verifiedArtifactDigest: Data, verifiedAt: TimeInterval, mutuallySupportedShapes: Set<ReviewedTool>) {
        self.connection = connection
        self.hostSession = hostSession
        self.endpointSession = endpointSession
        self.verifiedHelloDigest = verifiedHelloDigest
        self.verifiedEndpointKeyDigest = verifiedEndpointKeyDigest
        self.verifiedArtifactDigest = verifiedArtifactDigest
        self.verifiedAt = verifiedAt
        self.mutuallySupportedShapes = mutuallySupportedShapes
    }
}

/// Verifies possession of a configured public key for one short-lived
/// challenge and consistency with an independently observed peer identity.
/// It never generates a signing key, starts a process, performs code signing
/// checks, grants native access or sends any input events.
@MainActor final class WorkspaceHandshakeVerifier {
    let challenge: WorkspaceHandshakeChallenge
    private let key: Curve25519.Signing.PublicKey
    private let artifactDigest: Data
    private let issuedAt: TimeInterval
    private let clock: () -> TimeInterval
    private(set) var consumed = false

    init?(connection: UUID, hostSession: UUID, requested: Set<ReviewedTool>,
          expectedArtifactDigest: Data, expectedKey: Data, clock: @escaping () -> TimeInterval) {
        let tick = clock()
        guard connection != emptyUUID, hostSession != emptyUUID, connection != hostSession,
              expectedArtifactDigest.count == 32, expectedArtifactDigest.contains(where: { $0 != 0 }),
              expectedKey.count == 32, expectedKey.contains(where: { $0 != 0 }),
              let pinned = try? Curve25519.Signing.PublicKey(rawRepresentation: expectedKey),
              tick.isFinite else { return nil }
        self.challenge = WorkspaceHandshakeChallenge(connection: connection, hostSession: hostSession, requested: requested)
        self.key = pinned
        self.artifactDigest = expectedArtifactDigest
        self.issuedAt = tick
        self.clock = clock
    }

    func cancel() { consumed = true }

    /// Consume even a failed attempt. A new challenge and independently
    /// measured current peer are required before another verification.
    func verify(_ packet: Data, peer: WorkspaceObservedPeer?) -> WorkspaceHandshakeResult? {
        guard !consumed else { return nil }
        consumed = true
        let tick = clock(), elapsed = tick - issuedAt
        guard (0...2).contains(elapsed),
              let peer = peer, peer.measuredAt >= issuedAt, (0...0.5).contains(tick - peer.measuredAt),
              let (hello, signature) = WorkspaceHelloPayload.decode(packet),
              hello.connection == challenge.connection, hello.hostSession == challenge.hostSession,
              hello.nonce == challenge.nonce, hello.requested == challenge.requested,
              peer.connection == challenge.connection, peer.endpointSession == hello.endpointSession,
              peer.artifactDigest == artifactDigest, hello.artifactDigest == artifactDigest,
              let message = hello.signingBytes(), key.isValidSignature(signature, for: message)
        else { return nil }
        return WorkspaceHandshakeResult(connection: hello.connection, hostSession: hello.hostSession,
            endpointSession: hello.endpointSession, verifiedHelloDigest: Data(SHA256.hash(data: packet)),
            verifiedEndpointKeyDigest: Data(SHA256.hash(data: key.rawRepresentation)),
            verifiedArtifactDigest: artifactDigest, verifiedAt: tick, mutuallySupportedShapes: hello.offered)
    }
}
