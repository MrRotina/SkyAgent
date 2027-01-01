import Foundation
import CryptoKit

@main @MainActor enum WorkspaceMutualHandshakeChecks {
    private final class Clock { var value = 50.0 }
    private static let endpointDigest = Data(SHA256.hash(data: Data("synthetic endpoint identity".utf8)))
    private static let hostDigest = Data(SHA256.hash(data: Data("synthetic host identity".utf8)))
    private static let badDigest = Data(SHA256.hash(data: Data("unrelated synthetic identity".utf8)))
    private static let shapes: Set<ReviewedTool> = [.click, .scroll]

    @MainActor private struct Trial {
        // Keys are ephemeral test fixtures; no saved credential or real identity.
        let endpointKey = Curve25519.Signing.PrivateKey(), hostKey = Curve25519.Signing.PrivateKey()
        let connection = UUID(), hostSession = UUID()
        let time: Clock
        let endpoint: WorkspaceEndpointMutualSession
        let host: WorkspaceHandshakeVerifier
        init(allowed: Set<ReviewedTool> = shapes) {
            let clock = Clock()
            time = clock
            endpoint = WorkspaceEndpointMutualSession(connection: connection, expectedEndpointKey: endpointKey.publicKey.rawRepresentation,
                expectedEndpointDigest: endpointDigest, expectedHostKey: hostKey.publicKey.rawRepresentation,
                expectedHostDigest: hostDigest, allowedShapes: allowed, clock: { clock.value })!
            host = WorkspaceHandshakeVerifier(connection: connection, hostSession: hostSession, requested: shapes,
                expectedArtifactDigest: endpointDigest, expectedKey: endpointKey.publicKey.rawRepresentation,
                clock: { clock.value })!
        }
        func hello(session: UUID? = nil, offered: Set<ReviewedTool> = [.click],
                   digest: Data? = nil, key: Curve25519.Signing.PrivateKey? = nil) -> Data {
            let message = WorkspaceHelloPayload(connection: connection, hostSession: hostSession, nonce: host.challenge.nonce,
                endpointSession: session ?? endpoint.endpointSession, artifactDigest: digest ?? endpointDigest,
                requested: host.challenge.requested, offered: offered).signingBytes()!
            return message + (try! (key ?? endpointKey).signature(for: message))
        }
        func observedEndpoint() -> WorkspaceObservedPeer {
            WorkspaceObservedPeer(connection: connection, endpointSession: endpoint.endpointSession,
                                  artifactDigest: endpointDigest, measuredAt: time.value)
        }
        func observedHost(connection c: UUID? = nil, session s: UUID? = nil,
                          digest: Data? = nil, measuredAt: Double? = nil) -> WorkspaceObservedHost {
            WorkspaceObservedHost(connection: c ?? connection, hostSession: s ?? hostSession,
                                  artifactDigest: digest ?? hostDigest, measuredAt: measuredAt ?? time.value)
        }
        func negotiate() -> (Data, WorkspaceHostProofChallenge, WorkspaceHandshakeResult) {
            let packet = hello()
            guard let challenge = endpoint.begin(packet, challenge: host.challenge),
                  let hostProof = host.verify(packet, peer: observedEndpoint()),
                  challenge.bindsVerifiedEndpoint(hostProof, at: time.value)
            else { fatalError("fixture negotiation") }
            return (packet, challenge, hostProof)
        }
        func trustedHostPacket(_ challenge: WorkspaceHostProofChallenge,
                               _ proof: WorkspaceHandshakeResult) -> (WorkspaceHostProofIntent, Data) {
            guard let intent = challenge.authorizeHostProof(proof, at: time.value),
                  let payload = intent.issuePayload(hostArtifactDigest: hostDigest, at: time.value),
                  let bytes = payload.signingBytes() else { fatalError("missing host signing intent") }
            precondition(challenge.authorizeHostProof(proof, at: time.value) == nil)
            precondition(intent.issuePayload(hostArtifactDigest: hostDigest, at: time.value) == nil)
            return (intent, bytes + (try! hostKey.signature(for: bytes)))
        }
        func hostPacket(_ challenge: WorkspaceHostProofChallenge, connection c: UUID? = nil,
                        host h: UUID? = nil, endpoint e: UUID? = nil, nonce n: UUID? = nil,
                        transcript: Data? = nil, digest: Data? = nil,
                        key: Curve25519.Signing.PrivateKey? = nil) -> Data {
            let payload = WorkspaceHostProofPayload(connection: c ?? challenge.connection,
                hostSession: h ?? challenge.hostSession, endpointSession: e ?? challenge.endpointSession,
                nonce: n ?? challenge.nonce, helloDigest: transcript ?? challenge.helloDigest,
                hostArtifactDigest: digest ?? hostDigest)
            let message = payload.signingBytes()!
            return message + (try! (key ?? hostKey).signature(for: message))
        }
    }

    static func main() {
        let t = Trial()
        let (hello, challenge, checkedEndpoint) = t.negotiate()
        precondition(challenge.bindsVerifiedEndpoint(checkedEndpoint, at: t.time.value))
        let (intent, response) = t.trustedHostPacket(challenge, checkedEndpoint)
        precondition(response.count == WorkspaceHostProofPayload.packetSize)
        precondition(WorkspaceHostProofPayload.decode(response) != nil)
        guard let result = t.endpoint.verifyHost(response, host: t.observedHost()) else { fatalError("mutual proof") }
        let transcript = Data("SkyAgent.WorkspaceMutualTranscript.v1".utf8) + hello + response
        precondition(result.connection == t.connection && result.hostSession == t.hostSession &&
            result.endpointSession == t.endpoint.endpointSession && result.negotiatedShapes == [.click] &&
            result.transcriptDigest == Data(SHA256.hash(data: transcript)))
        let finishVerifier = WorkspaceMutualFinishVerifier(intent: intent, helloPacket: hello,
            signedHostProof: response, expectedEndpointKey: t.endpointKey.publicKey.rawRepresentation,
            expectedHostKey: t.hostKey.publicKey.rawRepresentation, expectedHostArtifactDigest: hostDigest,
            clock: { t.time.value })!
        let finalBytes = WorkspaceMutualFinishPayload(evidence: result).signingBytes()!
        let finishPacket = finalBytes + (try! t.endpointKey.signature(for: finalBytes))
        let finished = finishVerifier.verify(finishPacket, peer: t.observedEndpoint())
        precondition(finished?.connection == result.connection && finished?.hostSession == result.hostSession &&
            finished?.endpointSession == result.endpointSession && finished?.transcriptDigest == result.transcriptDigest &&
            finished?.negotiatedShapes == result.negotiatedShapes)
        precondition(finishVerifier.verify(finishPacket, peer: t.observedEndpoint()) == nil)
        precondition(WorkspaceMutualFinishVerifier(intent: intent, helloPacket: hello,
            signedHostProof: response, expectedEndpointKey: t.endpointKey.publicKey.rawRepresentation,
            expectedHostKey: t.hostKey.publicKey.rawRepresentation, expectedHostArtifactDigest: hostDigest,
            clock: { t.time.value }) == nil)

        precondition(t.endpoint.finished && t.endpoint.verifyHost(response, host: t.observedHost()) == nil)
        precondition(t.endpoint.begin(hello, challenge: t.host.challenge) == nil)
        precondition(ReviewedTool.workspaceSystem.isEmpty)
        print("PASS actual two-role Ed25519 proof and signed final round-trip receipt; no action capability")

        for failure in ["oldEndpointSession", "wrongEndpointKey", "wrongArtifact", "endpointPolicy", "expiredBeforeHello", "clockRollbackBeforeHello"] {
            let x = Trial(allowed: failure == "endpointPolicy" ? [] : shapes)
            let packet = x.hello(session: failure == "oldEndpointSession" ? UUID() : nil,
                digest: failure == "wrongArtifact" ? badDigest : nil,
                key: failure == "wrongEndpointKey" ? x.hostKey : nil)
            if failure == "expiredBeforeHello" { x.time.value += 2.01 }
            if failure == "clockRollbackBeforeHello" { x.time.value -= 0.01 }
            precondition(x.endpoint.begin(packet, challenge: x.host.challenge) == nil && x.endpoint.finished, failure)
            precondition(x.endpoint.begin(x.hello(), challenge: x.host.challenge) == nil, failure)
        }
        print("PASS six endpoint-side policy, signature, session and timing refusals")

        for failure in ["hostKey", "reflectedEndpointHello", "signature", "connection", "host", "endpoint", "nonce",
                        "transcript", "digest", "hostMissing", "hostConnection", "hostIdentity", "hostDigest",
                        "hostStale", "hostFuture", "hostPredatesChallenge", "expired", "rollback", "cancel", "truncated", "extra"] {
            let x = Trial()
            let (original, challenge, _) = x.negotiate()
            var packet = x.hostPacket(challenge)
            var observed: WorkspaceObservedHost? = x.observedHost()
            switch failure {
            case "hostKey": packet = x.hostPacket(challenge, key: x.endpointKey)
            case "reflectedEndpointHello": packet = original
            case "signature": packet[packet.count-1] ^= 1
            case "connection": packet = x.hostPacket(challenge, connection: UUID())
            case "host": packet = x.hostPacket(challenge, host: UUID())
            case "endpoint": packet = x.hostPacket(challenge, endpoint: UUID())
            case "nonce": packet = x.hostPacket(challenge, nonce: UUID())
            case "transcript": packet = x.hostPacket(challenge, transcript: badDigest)
            case "digest": packet = x.hostPacket(challenge, digest: badDigest)
            case "hostMissing": observed = nil
            case "hostConnection": observed = x.observedHost(connection: UUID())
            case "hostIdentity": observed = x.observedHost(session: UUID())
            case "hostDigest": observed = x.observedHost(digest: badDigest)
            case "hostStale": x.time.value += 0.6
            case "hostFuture": observed = x.observedHost(measuredAt: x.time.value + 0.01)
            case "hostPredatesChallenge": observed = x.observedHost(measuredAt: x.time.value - 0.01)
            case "expired": x.time.value += 2.01
            case "rollback": x.time.value -= 0.01
            case "cancel": x.endpoint.cancel()
            case "truncated": packet.removeLast()
            case "extra": packet.append(0)
            default: fatalError(failure)
            }
            precondition(x.endpoint.verifyHost(packet, host: observed) == nil && x.endpoint.finished, failure)
            precondition(x.endpoint.verifyHost(x.hostPacket(challenge), host: x.observedHost()) == nil, failure)
        }
        print("PASS 21 reflected, forged, malformed, mismatched, stale, cancelled host proofs; failed round cannot retry")

        let a = Trial(), (_, first, firstProof) = a.negotiate()
        let b = Trial(), (_, second, secondProof) = b.negotiate()
        precondition(!first.bindsVerifiedEndpoint(secondProof, at: a.time.value))
        precondition(!second.bindsVerifiedEndpoint(firstProof, at: b.time.value))
        precondition(!first.bindsVerifiedEndpoint(firstProof, at: firstProof.verifiedAt + 2.01))
        precondition(b.endpoint.verifyHost(a.hostPacket(first), host: b.observedHost()) == nil)
        // Distinct pins reject reflection/role collapse before any challenge.
        let common = t.endpointKey.publicKey.rawRepresentation
        precondition(WorkspaceEndpointMutualSession(connection: UUID(), expectedEndpointKey: common,
            expectedEndpointDigest: endpointDigest, expectedHostKey: common,
            expectedHostDigest: hostDigest, allowedShapes: shapes, clock: { 1 }) == nil)
        precondition(WorkspaceEndpointMutualSession(connection: UUID(), expectedEndpointKey: common,
            expectedEndpointDigest: endpointDigest, expectedHostKey: t.hostKey.publicKey.rawRepresentation,
            expectedHostDigest: endpointDigest, allowedShapes: shapes, clock: { 1 }) == nil)
        print("PASS verified-hello binding, cross-session replay rejection and distinct role pins")

        for failure in ["wrongEndpointKey", "reflectedHostProof", "signature", "transcript", "peerMissing", "peerIdentity",
                        "peerStale", "peerFuture", "expired", "cancel", "truncated"] {
            let x = Trial(), (hello, hc, ep) = x.negotiate()
            let (intent, response) = x.trustedHostPacket(hc, ep)
            let fv = WorkspaceMutualFinishVerifier(intent: intent, helloPacket: hello,
                signedHostProof: response, expectedEndpointKey: x.endpointKey.publicKey.rawRepresentation,
                expectedHostKey: x.hostKey.publicKey.rawRepresentation, expectedHostArtifactDigest: hostDigest,
                clock: { x.time.value })!
            guard let proof = x.endpoint.verifyHost(response, host: x.observedHost()) else { fatalError("host proof") }
            let bytes = WorkspaceMutualFinishPayload(evidence: proof).signingBytes()!
            let valid = bytes + (try! x.endpointKey.signature(for: bytes))
            var packet = valid
            var peer: WorkspaceObservedPeer? = x.observedEndpoint()
            switch failure {
            case "wrongEndpointKey": packet = bytes + (try! x.hostKey.signature(for: bytes))
            case "reflectedHostProof": packet = response
            case "signature": packet[packet.count - 1] ^= 1
            case "transcript":
                var changed = bytes
                changed[changed.count - 1] ^= 1
                packet = changed + (try! x.endpointKey.signature(for: changed))
            case "peerMissing": peer = nil
            case "peerIdentity":
                peer = WorkspaceObservedPeer(connection: x.connection, endpointSession: UUID(),
                    artifactDigest: endpointDigest, measuredAt: x.time.value)
            case "peerStale": x.time.value += 0.6
            case "peerFuture":
                peer = WorkspaceObservedPeer(connection: x.connection, endpointSession: x.endpoint.endpointSession,
                    artifactDigest: endpointDigest, measuredAt: x.time.value + 0.01)
            case "expired": x.time.value += 2.01
            case "cancel": fv.cancel()
            case "truncated": packet.removeLast()
            default: fatalError(failure)
            }
            precondition(fv.verify(packet, peer: peer) == nil && fv.consumed, failure)
            precondition(fv.verify(valid, peer: x.observedEndpoint()) == nil, failure)
        }
        let x = Trial(), (hello2, hc2, ep2) = x.negotiate()
        let (intent2, response2) = x.trustedHostPacket(hc2, ep2)
        precondition(WorkspaceMutualFinishVerifier(intent: intent2, helloPacket: hello2,
            signedHostProof: response2, expectedEndpointKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation,
            expectedHostKey: x.hostKey.publicKey.rawRepresentation, expectedHostArtifactDigest: hostDigest,
            clock: { x.time.value }) == nil)
        precondition(WorkspaceMutualFinishVerifier(intent: intent2, helloPacket: hello2,
            signedHostProof: response2, expectedEndpointKey: x.endpointKey.publicKey.rawRepresentation,
            expectedHostKey: x.hostKey.publicKey.rawRepresentation, expectedHostArtifactDigest: hostDigest,
            clock: { x.time.value }) == nil)

        let y = Trial(), (_, hc3, ep3) = y.negotiate()
        guard let intent3 = hc3.authorizeHostProof(ep3, at: y.time.value) else { fatalError("intent") }
        precondition(intent3.issuePayload(hostArtifactDigest: Data(), at: y.time.value) == nil)
        precondition(intent3.issuePayload(hostArtifactDigest: hostDigest, at: y.time.value) == nil)
        precondition(hc3.authorizeHostProof(ep3, at: y.time.value) == nil)
        print("PASS final host-side transcript proof: eleven negative cases, original key pin and nonrenewable intent/finish")
    }
}
