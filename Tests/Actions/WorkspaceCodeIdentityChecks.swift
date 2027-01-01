import Foundation
import XPC
import Dispatch

/// In-memory test bookkeeping only. Measurements never carry real paths,
/// process IDs, key material or audit tokens.
private final class ResultBox {
    private let lock = NSLock()
    private var result: (WorkspaceCodeIdentityMeasurement?, Bool)?
    private var peer: xpc_connection_t?
    func retain(_ connection: xpc_connection_t) { lock.lock(); peer = connection; lock.unlock() }
    func store(_ value: (WorkspaceCodeIdentityMeasurement?, Bool)) { lock.lock(); result = value; lock.unlock() }
    func read() -> (WorkspaceCodeIdentityMeasurement?, Bool)? { lock.lock(); defer { lock.unlock() }; return result }
    func cancel() { lock.lock(); let connection = peer; peer = nil; lock.unlock(); if let connection = connection { xpc_connection_cancel(connection) } }
}

@main enum WorkspaceCodeIdentityChecks {
    static func hex(_ value: String) -> Data? {
        let bytes = Array(value.utf8)
        guard bytes.count == 40 else { return nil }
        var result = Data()
        for i in stride(from: 0, to: bytes.count, by: 2) {
            guard let byte = UInt8(String(decoding: bytes[i...i+1], as: UTF8.self), radix: 16) else { return nil }
            result.append(byte)
        }
        return result
    }

    static func main() {
        // The test runner reads the public signing identity of its own
        // synthetic executable before launching this CLI. The extra optional
        // fixture is a separately supplied dedicated signed test bundle.
        let args = CommandLine.arguments
        precondition(args.count == 4 || args.count == 8)
        guard let selfHash = hex(args[2]), let selfPin = WorkspaceCodeIdentityPin.fixture(role: .endpoint,
            identifier: args[1], codeHash: selfHash, designated: args[3]) else { fatalError("fixture pin input") }
        guard let staticSelf = WorkspaceCodeIdentityVerifier.verifyStatic(URL(fileURLWithPath: args[0]).standardizedFileURL,
            pin: selfPin) else { fatalError("signed test executable did not match its pinned identity") }
        precondition(staticSelf.scope == .fixtureStatic && staticSelf.role == .endpoint &&
            staticSelf.measuredAt.isFinite && staticSelf.fingerprint == selfPin.identityFingerprint)
        print("PASS official static signature and designated requirement on signed synthetic executable")

        if args.count == 8 {
            guard let hash = hex(args[6]), let pin = WorkspaceCodeIdentityPin.fixture(role: .endpoint,
                identifier: args[5], codeHash: hash, designated: args[7]) else { fatalError("dedicated fixture pin input") }
            let path = URL(fileURLWithPath: args[4]).standardizedFileURL
            let checked = WorkspaceCodeIdentityVerifier.verifyStatic(path, pin: pin)
            precondition(checked?.scope == .fixtureStatic && checked?.fingerprint == pin.identityFingerprint)
            let wrongIdentifier = WorkspaceCodeIdentityPin.fixture(role: .endpoint, identifier: args[5] + ".wrong",
                codeHash: hash, designated: args[7])!
            var alteredHash = hash
            alteredHash[0] ^= 1
            let wrongHash = WorkspaceCodeIdentityPin.fixture(role: .endpoint, identifier: args[5],
                codeHash: alteredHash, designated: args[7])!
            // A permissive satisfying expression is still not the exact pinned
            // designated requirement; validate and compare the actual requirement.
            let wrongRequirement = WorkspaceCodeIdentityPin.fixture(role: .endpoint, identifier: args[5],
                codeHash: hash, designated: "always")!
            for wrong in [wrongIdentifier, wrongHash, wrongRequirement] {
                precondition(WorkspaceCodeIdentityVerifier.verifyStatic(path, pin: wrong) == nil)
            }
            let production = WorkspaceCodeIdentityPin.signed(role: .endpoint, identifier: args[5], team: "AAAAAAAAAA",
                codeHash: hash, designated: args[7])!
            precondition(WorkspaceCodeIdentityVerifier.verifyStatic(path, pin: production) == nil)
            precondition(WorkspaceCodeIdentityPair(host: selfPin, endpoint: pin) == nil)
            print("PASS dedicated read-only signed fixture; wrong identity, hash, designated requirement and production team refused")
        }
        let badIdentifier = WorkspaceCodeIdentityPin.fixture(role: .endpoint, identifier: "bad\" or always",
            codeHash: selfHash, designated: args[3])
        precondition(badIdentifier == nil)
        precondition(WorkspaceCodeIdentityPin.signed(role: .host, identifier: args[1], team: "\"invalid",
            codeHash: selfHash, designated: args[3]) == nil)
        precondition(WorkspaceCodeIdentityPin.fixture(role: .host, identifier: args[1],
            codeHash: Data(repeating: 0, count: 20), designated: args[3]) == nil)
        let localDictionary = xpc_dictionary_create(nil, nil, 0)
        precondition(WorkspaceCodeIdentityVerifier.verifyReceivedMessage(localDictionary, pin: selfPin) == nil)
        print("PASS malformed pins rejected; unconnected dictionary cannot impersonate a sender")

        // Distinct configured role pins alone never establish actual trust.
        var otherHash = selfHash
        otherHash[0] ^= 1
        let hostShape = WorkspaceCodeIdentityPin.signed(role: .host, identifier: "example.fixture.host",
            team: "AAAAAAAAAA", codeHash: selfHash, designated: args[3])!
        let endpointShape = WorkspaceCodeIdentityPin.signed(role: .endpoint, identifier: "example.fixture.endpoint",
            team: "AAAAAAAAAA", codeHash: otherHash, designated: args[3])!
        let sameIdentifier = WorkspaceCodeIdentityPin.signed(role: .endpoint, identifier: hostShape.identifier,
            team: "AAAAAAAAAA", codeHash: otherHash, designated: args[3])!
        let sameHash = WorkspaceCodeIdentityPin.signed(role: .endpoint, identifier: endpointShape.identifier,
            team: "AAAAAAAAAA", codeHash: selfHash, designated: args[3])!
        precondition(WorkspaceCodeIdentityPair(host: hostShape, endpoint: endpointShape) != nil)
        precondition(WorkspaceCodeIdentityPair(host: hostShape, endpoint: sameIdentifier) == nil)
        precondition(WorkspaceCodeIdentityPair(host: hostShape, endpoint: sameHash) == nil)
        precondition(WorkspaceCodeIdentityPair(host: endpointShape, endpoint: hostShape) == nil)
        precondition(hostShape.identityFingerprint != endpointShape.identityFingerprint)
        precondition(WorkspaceCodeIdentityPin.signed(role: .endpoint, identifier: "invalid..identifier",
            team: "AAAAAAAAAA", codeHash: selfHash, designated: args[3]) == nil)
        print("PASS distinct role identifier/hash configuration; no automatic same-code or ad-hoc trust")

        // A temporary test-only symlink is not the configured signed URL.
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("skyagent-code-fixture-" + UUID().uuidString)
        try! fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        let link = directory.appendingPathComponent("alias")
        try! fm.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: args[0]).standardizedFileURL)
        precondition(WorkspaceCodeIdentityVerifier.verifyStatic(link, pin: selfPin) == nil)
        print("PASS symlink substitution rejected; only exact configured file URL")

        // Anonymous same-process XPC connection; no Mach service, other process,
        // window access, input event or system permission.
        let queue = DispatchQueue(label: "skyagent.synthetic.identity")
        let signal = DispatchSemaphore(value: 0), box = ResultBox()
        let wrong = WorkspaceCodeIdentityPin.fixture(role: .endpoint, identifier: args[1] + ".wrong",
                                                     codeHash: selfHash, designated: args[3])!
        let listener = xpc_connection_create(nil, queue)
        xpc_connection_set_event_handler(listener) { event in
            if xpc_get_type(event) == XPC_TYPE_CONNECTION {
                let peer = event
                box.retain(peer)
                xpc_connection_set_event_handler(peer) { message in
                    if xpc_get_type(message) == XPC_TYPE_DICTIONARY {
                        let measurement = WorkspaceCodeIdentityVerifier.verifyReceivedMessage(message, pin: selfPin)
                        let refusal = WorkspaceCodeIdentityVerifier.verifyReceivedMessage(message, pin: wrong) == nil &&
                            WorkspaceCodeIdentityVerifier.verifyReceivedMessage(message, pin: endpointShape) == nil
                        box.store((measurement, refusal))
                        signal.signal()
                    }
                }
                xpc_connection_resume(peer)
            }
        }
        xpc_connection_resume(listener)
        let endpoint = xpc_endpoint_create(listener)
        let client = xpc_connection_create_from_endpoint(endpoint)
        xpc_connection_set_event_handler(client) { _ in }
        xpc_connection_resume(client)
        let message = xpc_dictionary_create(nil, nil, 0)
        // Untrusted payload identity claims must not be used by the verifier.
        xpc_dictionary_set_int64(message, "claimedPID", 1)
        xpc_dictionary_set_string(message, "claimedIdentifier", "not-the-sender")
        xpc_connection_send_message(client, message)
        let completion = signal.wait(timeout: .now() + 3)
        xpc_connection_cancel(client)
        box.cancel()
        xpc_connection_cancel(listener)
        guard completion == .success, let (checked, refused) = box.read() else { fatalError("anonymous synthetic XPC timed out") }
        precondition(checked?.scope == .fixtureSender && checked?.role == .endpoint &&
            (checked?.measuredAt ?? 0) >= staticSelf.measuredAt &&
            checked?.fingerprint == selfPin.identityFingerprint && refused)
        print("PASS Security.framework measured actual XPC sender from message despite false payload claims")
        print("PASS fixture identities cannot enter production pair or enable native execution")
    }
}
