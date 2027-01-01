import Foundation
import CryptoKit

private func mutualTranscript(_ hello: Data, _ proof: Data) -> Data {
    Data(SHA256.hash(data: Data("SkyAgent.WorkspaceMutualTranscript.v1".utf8) + hello + proof))
}

private let mutualEmptyID = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))

/// An endpoint-produced challenge binds the host's next proof to the exact
/// previously signed hello, including its original nonce and capabilities.
/// The host may sign only after its own trusted verifier accepts the hello.
/// This object is not a native authorization and does not sign anything.
struct WorkspaceHostProofChallenge {
    let connection, hostSession, endpointSession: UUID
    let nonce = UUID()
    let helloDigest: Data

    fileprivate init(hello: WorkspaceHelloPayload, packet: Data) {
        self.connection = hello.connection
        self.hostSession = hello.hostSession
        self.endpointSession = hello.endpointSession
        self.helloDigest = Data(SHA256.hash(data: packet))
    }

    /// Check the endpoint proof established by the host-side verifier, not
    /// a caller-supplied affirmative flag. Recheck at the signing boundary.
    /// Both times are from that host's own monotonic clock.
    @MainActor func bindsVerifiedEndpoint(_ proof: WorkspaceHandshakeResult, at hostTick: TimeInterval) -> Bool {
        connection == proof.connection && hostSession == proof.hostSession &&
        endpointSession == proof.endpointSession && helloDigest == proof.verifiedHelloDigest &&
        (0...2).contains(hostTick - proof.verifiedAt)
    }

    /// Claim the verified hello exactly once before exposing the host proof
    /// payload to a separately trusted signer.
    @MainActor func authorizeHostProof(_ proof: WorkspaceHandshakeResult, at hostTick: TimeInterval) -> WorkspaceHostProofIntent? {
        guard bindsVerifiedEndpoint(proof, at: hostTick), proof.claimHostProof() else { return nil }
        return WorkspaceHostProofIntent(challenge: self, endpointProof: proof, claimedAt: hostTick)
    }
}

/// Independently observed live host identity, supplied by the future endpoint
/// connection adapter rather than copied from the untrusted response.
struct WorkspaceObservedHost {
    let connection, hostSession: UUID
    let artifactDigest: Data
    let measuredAt: TimeInterval
}

/// Host proof has a separate fixed wire domain from the endpoint hello.
/// It cannot be accepted as an endpoint signature or as an action grant.
struct WorkspaceHostProofPayload: Equatable {
    let connection, hostSession, endpointSession, nonce: UUID
    let helloDigest, hostArtifactDigest: Data
    private static let prefix = Array("SkyAgent.WorkspaceHostProof".utf8)
    private static let version: UInt8 = 1
    static let unsignedSize = prefix.count + 1 + 16 * 4 + 32 * 2
    static let packetSize = unsignedSize + 64

    private var valid: Bool {
        [connection, hostSession, endpointSession, nonce].allSatisfy { $0 != mutualEmptyID } &&
        Set([connection, hostSession, endpointSession, nonce]).count == 4 &&
        helloDigest.count == 32 && helloDigest.contains { $0 != 0 } &&
        hostArtifactDigest.count == 32 && hostArtifactDigest.contains { $0 != 0 }
    }

    private static func append(_ uuid: UUID, to bytes: inout Data) {
        var raw = uuid.uuid
        withUnsafeBytes(of: &raw) { bytes.append(contentsOf: $0) }
    }

    private static func uuid(_ bytes: [UInt8], at i: Int) -> UUID {
        UUID(uuid: (bytes[i],bytes[i+1],bytes[i+2],bytes[i+3],bytes[i+4],bytes[i+5],bytes[i+6],bytes[i+7],
                    bytes[i+8],bytes[i+9],bytes[i+10],bytes[i+11],bytes[i+12],bytes[i+13],bytes[i+14],bytes[i+15]))
    }

    func signingBytes() -> Data? {
        guard valid else { return nil }
        var bytes = Data(Self.prefix)
        bytes.append(Self.version)
        for id in [connection, hostSession, endpointSession, nonce] { Self.append(id, to: &bytes) }
        bytes.append(helloDigest)
        bytes.append(hostArtifactDigest)
        return bytes
    }

    static func decode(_ packet: Data) -> (WorkspaceHostProofPayload, Data)? {
        guard packet.count == packetSize else { return nil }
        let bytes = Array(packet), n = prefix.count
        guard bytes.prefix(n).elementsEqual(prefix), bytes[n] == version else { return nil }
        let i = n + 1
        let result = WorkspaceHostProofPayload(connection: uuid(bytes, at: i), hostSession: uuid(bytes, at:i+16),
            endpointSession: uuid(bytes, at:i+32), nonce: uuid(bytes, at:i+48),
            helloDigest: Data(bytes[(i+64)..<(i+96)]), hostArtifactDigest: Data(bytes[(i+96)..<(i+128)]))
        guard let encoded = result.signingBytes(), encoded == Data(bytes.prefix(unsignedSize)) else { return nil }
        return (result, Data(bytes.suffix(64)))
    }
}

/// Reference-scoped, single-use host signing intent. This is bookkeeping,
/// not a key or a signing API. The trusted signer must sign only the exact
/// issued bytes. Recreating a finish verifier cannot renew the intent.
@MainActor final class WorkspaceHostProofIntent {
    fileprivate let challenge: WorkspaceHostProofChallenge
    fileprivate let endpointProof: WorkspaceHandshakeResult
    private let claimedAt: TimeInterval
    private var payloadClaimed = false
    private var finishClaimed = false
    private(set) var issuedPayload: WorkspaceHostProofPayload?

    fileprivate init(challenge: WorkspaceHostProofChallenge, endpointProof: WorkspaceHandshakeResult,
                     claimedAt: TimeInterval) {
        self.challenge = challenge
        self.endpointProof = endpointProof
        self.claimedAt = claimedAt
    }

    func issuePayload(hostArtifactDigest: Data, at tick: TimeInterval) -> WorkspaceHostProofPayload? {
        guard !payloadClaimed, !finishClaimed else { return nil }
        payloadClaimed = true
        guard (0...2).contains(tick - claimedAt), hostArtifactDigest != endpointProof.verifiedArtifactDigest,
              challenge.bindsVerifiedEndpoint(endpointProof, at: tick) else { return nil }
        let payload = WorkspaceHostProofPayload(connection: challenge.connection, hostSession: challenge.hostSession,
            endpointSession: challenge.endpointSession, nonce: challenge.nonce, helloDigest: challenge.helloDigest,
            hostArtifactDigest: hostArtifactDigest)
        guard payload.signingBytes() != nil else { return nil }
        issuedPayload = payload
        return payload
    }

    fileprivate func reserveFinish() -> Bool {
        guard !finishClaimed else { return false }
        finishClaimed = true
        return issuedPayload != nil
    }
}

/// Endpoint-side evidence of a matching signed round trip and independent
/// observed host identity. Not an active port, OS attestation, or consent.
struct WorkspaceMutualHandshakeEvidence: Equatable {
    let connection, hostSession, endpointSession: UUID
    let transcriptDigest: Data
    let negotiatedShapes: Set<ReviewedTool>

    fileprivate init(hello: WorkspaceHelloPayload, transcriptDigest: Data) {
        connection = hello.connection
        hostSession = hello.hostSession
        endpointSession = hello.endpointSession
        self.transcriptDigest = transcriptDigest
        negotiatedShapes = hello.offered
    }
}

/// The endpoint's own logical one-session verifier. Both role-specific key
/// and artifact pins must be independently configured. The session generates
/// its own endpoint identity; it never adopts one from the peer. There is no
/// key-generation, signature creation, process discovery or native input here.
@MainActor final class WorkspaceEndpointMutualSession {
    let endpointSession = UUID()
    let connection: UUID
    private let endpointKey: Curve25519.Signing.PublicKey
    private let hostKey: Curve25519.Signing.PublicKey
    private let endpointDigest, hostDigest: Data
    private let allowed: Set<ReviewedTool>
    private let clock: () -> TimeInterval
    private let createdAt: TimeInterval
    private var hello: WorkspaceHelloPayload?
    private var helloPacket: Data?
    private var hostChallenge: WorkspaceHostProofChallenge?
    private var challengeTick: TimeInterval?
    private(set) var started = false
    private(set) var finished = false

    init?(connection: UUID, expectedEndpointKey: Data, expectedEndpointDigest: Data,
          expectedHostKey: Data, expectedHostDigest: Data, allowedShapes: Set<ReviewedTool>,
          clock: @escaping () -> TimeInterval) {
        let tick = clock()
        guard connection != mutualEmptyID, tick.isFinite,
              expectedEndpointKey != expectedHostKey, expectedEndpointDigest != expectedHostDigest,
              [expectedEndpointKey, expectedHostKey, expectedEndpointDigest, expectedHostDigest]
                .allSatisfy({ $0.count == 32 && $0.contains(where: { $0 != 0 }) }),
              let endpoint = try? Curve25519.Signing.PublicKey(rawRepresentation: expectedEndpointKey),
              let host = try? Curve25519.Signing.PublicKey(rawRepresentation: expectedHostKey)
        else { return nil }
        self.connection = connection
        self.endpointKey = endpoint
        self.hostKey = host
        self.endpointDigest = expectedEndpointDigest
        self.hostDigest = expectedHostDigest
        self.allowed = allowedShapes
        self.clock = clock
        self.createdAt = tick
    }

    func cancel() { finished = true; hello = nil; helloPacket = nil; hostChallenge = nil; challengeTick = nil }

    /// The endpoint verifies its own held signed hello against the exact
    /// incoming challenge and independently configured policy. Never derive or
    /// reuse an endpoint session or tool policy from an untrusted packet.
    func begin(_ signedHello: Data, challenge: WorkspaceHandshakeChallenge) -> WorkspaceHostProofChallenge? {
        guard !started, !finished else { return nil }
        started = true
        let tick = clock()
        guard (0...2).contains(tick - createdAt),
              challenge.connection == connection,
              let (hello, signature) = WorkspaceHelloPayload.decode(signedHello),
              hello.connection == connection, hello.hostSession == challenge.hostSession,
              hello.nonce == challenge.nonce, hello.requested == challenge.requested,
              hello.endpointSession == endpointSession, hello.artifactDigest == endpointDigest,
              hello.offered.isSubset(of: allowed),
              let signed = hello.signingBytes(), endpointKey.isValidSignature(signature, for: signed)
        else { cancel(); return nil }
        let proof = WorkspaceHostProofChallenge(hello: hello, packet: signedHello)
        self.hello = hello
        self.helloPacket = signedHello
        self.hostChallenge = proof
        self.challengeTick = tick
        return proof
    }

    /// Consume even a failed attempt, and erase one-session transcript state.
    /// The proof is accepted only with an independently observed fresh host.
    func verifyHost(_ packet: Data, host: WorkspaceObservedHost?) -> WorkspaceMutualHandshakeEvidence? {
        guard !finished else { return nil }
        defer { cancel() }
        let tick = clock()
        guard started, let hello = hello, let original = helloPacket,
              let challenge = hostChallenge, let issued = challengeTick,
              (0...2).contains(tick - issued), (0...4).contains(tick - createdAt),
              let host = host, host.measuredAt >= issued, (0...0.5).contains(tick - host.measuredAt),
              let (proof, signature) = WorkspaceHostProofPayload.decode(packet),
              proof.connection == challenge.connection, proof.hostSession == challenge.hostSession,
              proof.endpointSession == challenge.endpointSession, proof.nonce == challenge.nonce,
              proof.helloDigest == challenge.helloDigest, proof.hostArtifactDigest == hostDigest,
              host.connection == connection, host.hostSession == challenge.hostSession,
              host.artifactDigest == hostDigest, let raw = proof.signingBytes(),
              hostKey.isValidSignature(signature, for: raw)
        else { return nil }
        // Both constituent packets have fixed canonical lengths. Prefix the
        // combined transcript separately from either role's signature domain.
        return WorkspaceMutualHandshakeEvidence(hello: hello, transcriptDigest: mutualTranscript(original, packet))
    }
}

/// A final role-separated receipt of the exact two-signature transcript,
/// signed by the already authenticated endpoint only after it accepts the
/// host proof. Until this is verified, the host has no confirmed round trip.
struct WorkspaceMutualFinishPayload: Equatable {
    let connection, hostSession, endpointSession: UUID
    let transcriptDigest: Data
    private static let prefix = Array("SkyAgent.WorkspaceMutualFinish".utf8)
    private static let version: UInt8 = 1
    static let unsignedSize = prefix.count + 1 + 16 * 3 + 32
    static let packetSize = unsignedSize + 64

    init(evidence: WorkspaceMutualHandshakeEvidence) {
        self.init(connection: evidence.connection, hostSession: evidence.hostSession,
                  endpointSession: evidence.endpointSession, transcriptDigest: evidence.transcriptDigest)
    }

    private init(connection: UUID, hostSession: UUID, endpointSession: UUID, transcriptDigest: Data) {
        self.connection = connection
        self.hostSession = hostSession
        self.endpointSession = endpointSession
        self.transcriptDigest = transcriptDigest
    }

    private static func append(_ uuid: UUID, to bytes: inout Data) {
        var raw = uuid.uuid
        withUnsafeBytes(of: &raw) { bytes.append(contentsOf: $0) }
    }

    private static func uuid(_ bytes: [UInt8], at i: Int) -> UUID {
        UUID(uuid: (bytes[i],bytes[i+1],bytes[i+2],bytes[i+3],bytes[i+4],bytes[i+5],bytes[i+6],bytes[i+7],
                    bytes[i+8],bytes[i+9],bytes[i+10],bytes[i+11],bytes[i+12],bytes[i+13],bytes[i+14],bytes[i+15]))
    }

    func signingBytes() -> Data? {
        let ids = [connection, hostSession, endpointSession]
        guard ids.allSatisfy({ $0 != mutualEmptyID }), Set(ids).count == 3,
              transcriptDigest.count == 32, transcriptDigest.contains(where: { $0 != 0 }) else { return nil }
        var bytes = Data(Self.prefix)
        bytes.append(Self.version)
        for id in ids { Self.append(id, to: &bytes) }
        bytes.append(transcriptDigest)
        return bytes
    }

    static func decode(_ packet: Data) -> (WorkspaceMutualFinishPayload, Data)? {
        guard packet.count == packetSize else { return nil }
        let bytes = Array(packet), n = prefix.count
        guard bytes.prefix(n).elementsEqual(prefix), bytes[n] == version else { return nil }
        let i = n + 1
        let result = WorkspaceMutualFinishPayload(connection: uuid(bytes, at:i), hostSession: uuid(bytes, at:i+16),
            endpointSession: uuid(bytes, at:i+32), transcriptDigest: Data(bytes[(i+48)..<(i+80)]))
        guard let encoded = result.signingBytes(), encoded == Data(bytes.prefix(unsignedSize)) else { return nil }
        return (result, Data(bytes.suffix(64)))
    }
}

struct WorkspaceConfirmedRoundTrip: Equatable {
    let connection, hostSession, endpointSession: UUID
    let transcriptDigest: Data
    let negotiatedShapes: Set<ReviewedTool>

    @MainActor fileprivate init(proof: WorkspaceHandshakeResult, transcriptDigest: Data) {
        self.connection = proof.connection
        self.hostSession = proof.hostSession
        self.endpointSession = proof.endpointSession
        self.transcriptDigest = transcriptDigest
        self.negotiatedShapes = proof.mutuallySupportedShapes
    }
}

/// Host-side verification of the endpoint's final receipt. It uses the
/// original proven endpoint key and transcript, not a newly advertised key.
/// No signing operation or native route is provided.
@MainActor final class WorkspaceMutualFinishVerifier {
    private let endpointProof: WorkspaceHandshakeResult
    private let endpointKey: Curve25519.Signing.PublicKey
    private let transcriptDigest: Data
    private let issuedAt: TimeInterval
    private let clock: () -> TimeInterval
    private(set) var consumed = false

    init?(intent: WorkspaceHostProofIntent, helloPacket: Data,
          signedHostProof: Data, expectedEndpointKey: Data, expectedHostKey: Data, expectedHostArtifactDigest: Data,
          clock: @escaping () -> TimeInterval) {
        let tick = clock(), endpointProof = intent.endpointProof, hostChallenge = intent.challenge
        guard intent.reserveFinish(), let issued = intent.issuedPayload,
              endpointProof.verifiedHelloDigest == Data(SHA256.hash(data: helloPacket)),
              endpointProof.verifiedEndpointKeyDigest == Data(SHA256.hash(data: expectedEndpointKey)),
              expectedEndpointKey != expectedHostKey, expectedHostArtifactDigest != endpointProof.verifiedArtifactDigest,
              hostChallenge.bindsVerifiedEndpoint(endpointProof, at: tick),
              let endpoint = try? Curve25519.Signing.PublicKey(rawRepresentation: expectedEndpointKey),
              let host = try? Curve25519.Signing.PublicKey(rawRepresentation: expectedHostKey),
              let (proof, signature) = WorkspaceHostProofPayload.decode(signedHostProof), proof == issued,
              proof.connection == hostChallenge.connection, proof.hostSession == hostChallenge.hostSession,
              proof.endpointSession == hostChallenge.endpointSession, proof.nonce == hostChallenge.nonce,
              proof.helloDigest == hostChallenge.helloDigest, proof.hostArtifactDigest == expectedHostArtifactDigest,
              let raw = proof.signingBytes(), host.isValidSignature(signature, for: raw)
        else { return nil }
        self.endpointProof = endpointProof
        self.endpointKey = endpoint
        self.transcriptDigest = mutualTranscript(helloPacket, signedHostProof)
        self.issuedAt = tick
        self.clock = clock
    }

    func cancel() { consumed = true }

    func verify(_ packet: Data, peer: WorkspaceObservedPeer?) -> WorkspaceConfirmedRoundTrip? {
        guard !consumed else { return nil }
        consumed = true
        let tick = clock()
        guard (0...2).contains(tick - issuedAt), (0...4).contains(tick - endpointProof.verifiedAt),
              let peer = peer, peer.measuredAt >= issuedAt, (0...0.5).contains(tick - peer.measuredAt),
              peer.connection == endpointProof.connection, peer.endpointSession == endpointProof.endpointSession,
              peer.artifactDigest == endpointProof.verifiedArtifactDigest,
              let (finish, signature) = WorkspaceMutualFinishPayload.decode(packet),
              finish.connection == endpointProof.connection, finish.hostSession == endpointProof.hostSession,
              finish.endpointSession == endpointProof.endpointSession, finish.transcriptDigest == transcriptDigest,
              let raw = finish.signingBytes(), endpointKey.isValidSignature(signature, for: raw)
        else { return nil }
        return WorkspaceConfirmedRoundTrip(proof: endpointProof, transcriptDigest: transcriptDigest)
    }
}
