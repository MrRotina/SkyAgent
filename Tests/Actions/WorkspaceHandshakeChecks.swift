import Foundation
import CryptoKit

@main @MainActor enum WorkspaceHandshakeChecks {
    private final class Clock { var now = 10.0 }
    private static let artifact = Data(SHA256.hash(data: Data("synthetic endpoint fixture".utf8)))
    private static let alternate = Data(SHA256.hash(data: Data("other synthetic fixture".utf8)))
    private static let shapes = Set([ReviewedTool.click, .scroll])

    @MainActor private struct Fixture {
        let clock = Clock()
        // Ephemeral, synthetic key only. Never stored or emitted.
        let key = Curve25519.Signing.PrivateKey()
        let connection = UUID(), host = UUID(), endpoint = UUID()
        func verifier() -> WorkspaceHandshakeVerifier {
            WorkspaceHandshakeVerifier(connection: connection, hostSession: host,
                requested: shapes, expectedArtifactDigest: artifact, expectedKey: key.publicKey.rawRepresentation,
                clock: { clock.now })!
        }
        func payload(_ verifier: WorkspaceHandshakeVerifier, connection c: UUID? = nil, host h: UUID? = nil,
                     nonce n: UUID? = nil, endpoint e: UUID? = nil, digest: Data? = nil,
                     requested: Set<ReviewedTool> = shapes, offered: Set<ReviewedTool> = [.click]) -> WorkspaceHelloPayload {
            WorkspaceHelloPayload(connection: c ?? connection, hostSession: h ?? host, nonce: n ?? verifier.challenge.nonce,
                                  endpointSession: e ?? endpoint, artifactDigest: digest ?? artifact,
                                  requested: requested, offered: offered)
        }
        func packet(_ payload: WorkspaceHelloPayload, signingKey: Curve25519.Signing.PrivateKey? = nil) -> Data {
            let raw = payload.signingBytes()!
            return raw + (try! (signingKey ?? key).signature(for: raw))
        }
        func peer(connection c: UUID? = nil, endpoint e: UUID? = nil, digest: Data? = nil, measuredAt: TimeInterval? = nil) -> WorkspaceObservedPeer {
            WorkspaceObservedPeer(connection: c ?? connection, endpointSession: e ?? endpoint,
                                  artifactDigest: digest ?? artifact, measuredAt: measuredAt ?? clock.now)
        }
    }

    static func main() {
        let f = Fixture()
        let v = f.verifier()
        let hello = f.payload(v)
        let packet = f.packet(hello)
        precondition(packet.count == WorkspaceHelloPayload.packetSize)
        precondition(WorkspaceHelloPayload.decode(packet)?.0 == hello)
        let proof = v.verify(packet, peer: f.peer())
        precondition(proof?.connection == f.connection && proof?.hostSession == f.host &&
            proof?.endpointSession == f.endpoint && proof?.mutuallySupportedShapes == [.click] &&
            proof?.verifiedHelloDigest == Data(SHA256.hash(data: packet)) && proof?.verifiedAt == f.clock.now)
        precondition(v.consumed && v.verify(packet, peer: f.peer()) == nil)
        let next = f.verifier()
        precondition(next.challenge.nonce != v.challenge.nonce && next.verify(packet, peer:f.peer()) == nil)
        print("PASS actual Ed25519 challenge proof, mutually supported shapes, one-use challenge and cross-session replay refusal")

        let empty = f.verifier()
        let noShapes = f.packet(f.payload(empty, offered: []))
        precondition(empty.verify(noShapes, peer: f.peer())?.mutuallySupportedShapes.isEmpty == true)
        precondition(f.payload(f.verifier(), offered: [.type]).signingBytes() == nil)
        precondition(ReviewedTool.workspaceSystem.isEmpty)
        print("PASS offered capability subset and empty negotiation, no production capability")

        let edge = Fixture(), edgeV = edge.verifier(), edgePacket = edge.packet(edge.payload(edgeV))
        edge.clock.now += 1.5
        let latestPeer = edge.peer()
        edge.clock.now += 0.5
        precondition(edgeV.verify(edgePacket, peer: latestPeer) != nil)
        print("PASS inclusive two-second challenge and half-second independent peer measurement bounds")

        for kind in ["wrongKey", "signature", "connection", "host", "nonce", "endpoint", "digest", "requested",
                     "peerMissing", "peerConnection", "peerEndpoint", "peerDigest", "peerStale", "peerFuture", "peerPredatesChallenge", "truncated", "extra", "prefix", "version", "unknownMask",
                     "escalatedMask", "changedSubset", "expired", "clockRollback", "cancelled"] {
            let t = Fixture(), v = t.verifier()
            var packet = t.packet(t.payload(v))
            var peer: WorkspaceObservedPeer? = t.peer()
            switch kind {
            case "wrongKey": packet = t.packet(t.payload(v), signingKey: Curve25519.Signing.PrivateKey())
            case "signature": packet[packet.count-1] ^= 1
            case "connection": packet = t.packet(t.payload(v, connection: UUID()))
            case "host": packet = t.packet(t.payload(v, host: UUID()))
            case "nonce": packet = t.packet(t.payload(v, nonce: UUID()))
            case "endpoint": packet = t.packet(t.payload(v, endpoint: UUID()))
            case "digest": packet = t.packet(t.payload(v, digest: alternate))
            case "requested": packet = t.packet(t.payload(v, requested: [.click]))
            case "peerMissing": peer = nil
            case "peerConnection": peer = t.peer(connection: UUID())
            case "peerEndpoint": peer = t.peer(endpoint: UUID())
            case "peerDigest": peer = t.peer(digest: alternate)
            case "peerStale": t.clock.now += 0.6
            case "peerFuture": peer = t.peer(measuredAt: t.clock.now + 0.01)
            case "peerPredatesChallenge": peer = t.peer(measuredAt: t.clock.now - 0.01)
            case "truncated": packet.removeLast()
            case "extra": packet.append(0)
            case "prefix": packet[0] ^= 1
            case "version": packet[Array("SkyAgent.WorkspaceHello".utf8).count] = 2
            case "unknownMask": packet[WorkspaceHelloPayload.unsignedSize-1] = 0x80
            case "escalatedMask":
                // Even independently signed malformed capability bytes fail.
                var bytes = Data(packet.prefix(WorkspaceHelloPayload.unsignedSize))
                bytes[bytes.count-1] = 0x04
                packet = bytes + (try! t.key.signature(for: bytes))
            case "changedSubset": packet[WorkspaceHelloPayload.unsignedSize-1] = 0x02
            case "expired": t.clock.now += 2.01
            case "clockRollback": t.clock.now -= 0.01
            case "cancelled": v.cancel()
            default: fatalError(kind)
            }
            precondition(v.verify(packet, peer: peer) == nil && v.consumed, kind)
            precondition(v.verify(t.packet(t.payload(v)), peer: t.peer()) == nil, kind)
        }
        print("PASS 25 malformed, wrong-identity, forged, stale, cancelled and capability-escalation cases; no retry")

        let zero = Data(repeating: 0, count: 32)
        precondition(WorkspaceHandshakeVerifier(connection: UUID(), hostSession: UUID(), requested: shapes,
            expectedArtifactDigest: artifact, expectedKey: zero, clock: { 1 }) == nil)
        precondition(WorkspaceHandshakeVerifier(connection: UUID(), hostSession: UUID(), requested: shapes,
            expectedArtifactDigest: Data(), expectedKey: f.key.publicKey.rawRepresentation, clock: { 1 }) == nil)
        precondition(WorkspaceHandshakeVerifier(connection: UUID(), hostSession: UUID(), requested: shapes,
            expectedArtifactDigest: artifact, expectedKey: f.key.publicKey.rawRepresentation, clock: { .infinity }) == nil)
        let alias = f.verifier(), zeroID = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))
        precondition(f.payload(alias, endpoint: f.connection).signingBytes() == nil)
        precondition(f.payload(alias, endpoint: zeroID).signingBytes() == nil)
        precondition(WorkspaceHandshakeVerifier(connection: f.connection, hostSession: f.connection, requested: shapes,
            expectedArtifactDigest: artifact, expectedKey: f.key.publicKey.rawRepresentation, clock: { 1 }) == nil)
        print("PASS malformed key, digest, duplicated/zero identity and clock pins refused; ephemeral fixture signing only")
    }
}
