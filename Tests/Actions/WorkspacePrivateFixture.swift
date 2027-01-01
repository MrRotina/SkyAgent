import Foundation
import CryptoKit
import Darwin

// Dedicated test-only process. No AppKit, system input, global service,
// permission or production transport. The parent creates a private socket
// directory and pins separately compiled process identities before launch.
private enum Failure: Error { case rejected, disconnected }
private func require(_ result: Bool) throws { if !result { throw Failure.rejected } }
private func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
private func nonce() -> Data { Curve25519.Signing.PrivateKey().rawRepresentation }

private func address(_ path: String) throws -> sockaddr_un {
    var a = sockaddr_un()
    let bytes = Array(path.utf8CString)
    try require(bytes.count <= MemoryLayout.size(ofValue: a.sun_path))
    a.sun_family = sa_family_t(AF_UNIX)
    a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &a.sun_path) { raw in
        raw.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
    }
    return a
}
private func openSocket() throws -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    try require(fd >= 0)
    var timeout = timeval(tv_sec: 3, tv_usec: 0), yes: Int32 = 1
    guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
          setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
          setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
        close(fd); throw Failure.rejected
    }
    return fd
}
private func waitReadable(_ fd: Int32) throws {
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    try require(poll(&p, 1, 3000) == 1 && (p.revents & Int16(POLLIN)) != 0)
}
private func sendAll(_ fd: Int32, _ data: Data) throws {
    var n = 0
    while n < data.count {
        let written = data.withUnsafeBytes { raw in send(fd, raw.baseAddress!.advanced(by: n), data.count-n, 0) }
        try require(written > 0)
        n += written
    }
}
private func receive(_ fd: Int32, _ count: Int, pin: WorkspaceCodeIdentityPin) throws -> Data {
    // Verify before and after reading every bounded fixed-size frame. Audit
    // token is connection scoped; this test never transfers descriptors.
    try require(WorkspaceCodeIdentityVerifier.verifyFixtureSocketPeer(fd, pin: pin)?.scope == .fixtureSender)
    try require(count > 0 && count <= 512)
    var result = Data(count: count), n = 0
    while n < count {
        let got = result.withUnsafeMutableBytes { raw in recv(fd, raw.baseAddress!.advanced(by: n), count-n, 0) }
        if got == 0 { throw Failure.disconnected }
        try require(got > 0)
        n += got
    }
    try require(WorkspaceCodeIdentityVerifier.verifyFixtureSocketPeer(fd, pin: pin)?.scope == .fixtureSender)
    return result
}
private func parseHex(_ text: String) -> Data? {
    let bytes = Array(text.utf8)
    guard bytes.count == 40 else { return nil }
    var data = Data()
    for i in stride(from: 0, to: bytes.count, by: 2) {
        guard let value = UInt8(String(decoding: bytes[i...i+1], as: UTF8.self), radix: 16) else { return nil }
        data.append(value)
    }
    return data
}
private func signed(_ tag: UInt8, _ body: Data, _ key: Curve25519.Signing.PrivateKey) throws -> Data {
    let bytes = Data([tag]) + body
    return bytes + (try key.signature(for: Data("SkyAgent.PrivateFixture.v1".utf8) + bytes))
}
private func verify(_ data: Data, _ tag: UInt8, _ body: Data, _ key: Curve25519.Signing.PublicKey) throws {
    let bytes = Data([tag]) + body
    try require(data.count == bytes.count + 64 && data.prefix(bytes.count) == bytes &&
        key.isValidSignature(Data(data.suffix(64)), for: Data("SkyAgent.PrivateFixture.v1".utf8) + bytes))
}

/// The only fixture resource is an in-memory, bounded read lease. Both its
/// actual value read and release are checked under the same local lock.
private final class ReadLease: WorkspaceWatchdogFixture, @unchecked Sendable {
    private let lock = NSLock()
    private var owner: UUID?
    private var attempts = 0, releases = 0
    private let deadline = ContinuousClock().now.advanced(by: .seconds(2))
    func attempt(_ request: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard owner == nil, attempts == 0 else { return false }
        attempts += 1; owner = request
        return ContinuousClock().now < deadline
    }
    func read(_ request: UUID) -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard owner == request, ContinuousClock().now < deadline else { return nil }
        return Data([42])
    }
    func release(_ request: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard owner == request else { return false }
        releases += 1; owner = nil
        return owner == nil
    }
    func held(_ request: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }; return owner == request
    }
    func independentlyReleased() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return owner == nil && attempts == 1 && releases == 1
    }
}

@main private enum WorkspacePrivateFixture {
    static func main() async {
        do { try await run() } catch { fputs("fixture rejected\n", stderr); exit(2) }
    }
    static func run() async throws {
        let args = CommandLine.arguments
        try require(args.count == 6)
        let path = args[1], mode = args[5]
        #if FIXTURE_ENDPOINT
        let role = WorkspaceCodeRole.host
        #else
        let role = WorkspaceCodeRole.endpoint
        #endif
        guard let hash = parseHex(args[3]), let pin = WorkspaceCodeIdentityPin.fixture(role: role,
            identifier: args[2], codeHash: hash, designated: args[4]) else { throw Failure.rejected }
        var addr = try address(path)
        let socketFD = try openSocket()
        defer { close(socketFD) }
        #if FIXTURE_ENDPOINT
        try require(withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }} == 0)
        try require(chmod(path, 0o600) == 0 && listen(socketFD, 1) == 0)
        try waitReadable(socketFD)
        let fd = accept(socketFD, nil, nil)
        try require(fd >= 0)
        defer { close(fd) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0), yes: Int32 = 1
        try require(setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 &&
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 &&
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0)
        try await endpoint(fd, pin, mode)
        #else
        try require(withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }} == 0)
        try host(socketFD, pin, mode)
        #endif
    }
    private static func endpoint(_ fd: Int32, _ pin: WorkspaceCodeIdentityPin, _ mode: String) async throws {
        // Initial public keys are received only through the kernel-pinned
        // fixture channel, never asserted as independently provisioned keys.
        let first = try receive(fd, 64, pin: pin)
        let peer = try Curve25519.Signing.PublicKey(rawRepresentation: first.suffix(32))
        let key = Curve25519.Signing.PrivateKey()
        let second = nonce() + key.publicKey.rawRepresentation
        let transcript = digest(first + second)
        try sendAll(fd, second + signed(1, transcript, key))
        let proof = try receive(fd, 97, pin: pin)
        try verify(proof, 2, transcript, peer)
        let session = digest(transcript + proof)
        // A single local lease belongs to this already authenticated session,
        // not to any peer-supplied UUID or new request. No native action.
        let request = UUID(), resource = ReadLease()
        let watchdog = WorkspaceStopWatchdog(request: request)
        let job = Task { await watchdog.run(request: request, occupancy: .seconds(2), fixture: resource) }
        // Local timer governs the resource independently of socket reads.
        // Shutdown wakes a blocked reader on timeout; it never closes or
        // transfers the fd, and we await the observer before deferred close.
        let observer = Task.detached {
            let outcome = await job.value
            if outcome.disposition == .released && resource.independentlyReleased() {
                print("WATCHDOG released \(outcome.reason.rawValue) count=1")
            }
            if outcome.reason == .timeout || outcome.disposition != .released {
                _ = shutdown(fd, SHUT_RDWR)
            }
            return outcome
        }
        do {
            let until = ContinuousClock().now.advanced(by: .milliseconds(500))
            while !resource.held(request) {
                try require(ContinuousClock().now < until)
                try await Task.sleep(for: .milliseconds(1))
            }
            try sendAll(fd, signed(3, session, key))
            for sequence in UInt8(1)...2 {
                let command = try receive(fd, 99, pin: pin)
                if command.first == 7 {
                    // Exact signed session-bound stop, separate from command.
                    try verify(command, 7, session + Data([sequence, 0]), peer)
                    let stopped = await watchdog.stop(request: request, reason: .stop)
                    let outcome = await observer.value
                    try require(stopped == outcome && outcome.reason == .stop &&
                        outcome.disposition == .released && resource.independentlyReleased())
                    let receipt = try signed(8, session + Data([sequence]) + digest(command) + Data([1]), key)
                    try sendAll(fd, receipt)
                    // Keep the sender alive during the host's post-read
                    // Security measurement. An ACK cannot renew the lease.
                    try verify(receive(fd, 129, pin: pin), 9, session + digest(receipt), peer)
                    return
                }
                let expected = session + Data([sequence, 1])
                try verify(command, 4, expected, peer)
                guard let value = resource.read(request) else { throw Failure.rejected }
                let body = session + Data([sequence]) + digest(command) + value
                var receipt = try signed(5, body, key)
                if mode == "tamper" { receipt[receipt.count-1] ^= 1 }
                // Recheck the lease before returning a receipt. Any read
                // completed after terminal timeout cannot return a new value.
                try require(resource.read(request) == value)
                try sendAll(fd, receipt)
            }
            let done = try receive(fd, 97, pin: pin)
            try verify(done, 6, session, peer)
            let stopped = await watchdog.stop(request: request, reason: .completed)
            let outcome = await observer.value
            try require(stopped == outcome && outcome.reason == .completed &&
                outcome.disposition == .released && resource.independentlyReleased())
            print("PASS endpoint: two verified read-only command receipts")
        } catch {
            let reason: WorkspaceStopWatchdog.Reason
            if case Failure.disconnected = error { reason = .disconnected } else { reason = .cancelled }
            _ = await watchdog.stop(request: request, reason: reason)
            let outcome = await observer.value
            // Do not claim successful release if the independently observed
            // resource contradicts the watchdog, or if none was acquired.
            try require(outcome.disposition != .released || resource.independentlyReleased())
            throw error
        }
    }
    private static func host(_ fd: Int32, _ pin: WorkspaceCodeIdentityPin, _ mode: String) throws {
        let key = Curve25519.Signing.PrivateKey()
        let first = nonce() + key.publicKey.rawRepresentation
        try sendAll(fd, first)
        let response = try receive(fd, 161, pin: pin)
        let second = Data(response.prefix(64))
        let peer = try Curve25519.Signing.PublicKey(rawRepresentation: second.suffix(32))
        let transcript = digest(first + second)
        try verify(Data(response.suffix(97)), 1, transcript, peer)
        let proof = try signed(2, transcript, key)
        try sendAll(fd, proof)
        let session = digest(transcript + proof)
        try verify(receive(fd, 97, pin: pin), 3, session, peer)
        if mode == "disconnect" {
            try require(shutdown(fd, SHUT_WR) == 0)
            var byte: UInt8 = 0
            try require(recv(fd, &byte, 1, 0) == 0)
            print("PASS host: connected peer closed after disconnect")
            return
        }
        if mode == "timeout" {
            // Keep the channel open without any new input or stop request.
            let start = ContinuousClock().now
            var byte: UInt8 = 0
            try require(recv(fd, &byte, 1, 0) == 0)
            let elapsed = start.duration(to: ContinuousClock().now)
            try require(elapsed >= .milliseconds(1200) && elapsed < .milliseconds(2900))
            print("PASS host: endpoint timeout closed live idle connection")
            return
        }
        if mode == "stop" {
            let packet = try signed(7, session + Data([1, 0]), key)
            try sendAll(fd, packet)
            let receipt = try receive(fd, 131, pin: pin)
            try verify(receipt, 8, session + Data([1]) + digest(packet) + Data([1]), peer)
            try sendAll(fd, signed(9, session + digest(receipt), key))
            var byte: UInt8 = 0
            try require(recv(fd, &byte, 1, 0) == 0)
            print("PASS host: signed stop release receipt")
            return
        }
        for sequence in UInt8(1)...2 {
            let wireSequence = mode == "replay" && sequence == 2 ? UInt8(1) : sequence
            let operation = mode == "forbidden" ? UInt8(2) : UInt8(1)
            let command = try signed(4, session + Data([wireSequence, operation]), key)
            try sendAll(fd, command)
            let receipt = try receive(fd, 131, pin: pin)
            try verify(receipt, 5, session + Data([sequence]) + digest(command) + Data([42]), peer)
        }
        try sendAll(fd, signed(6, session, key))
        // Keep the sender alive until the endpoint has verified its ACK
        // and closed the dedicated connection. Timeout is a rejection.
        var extra: UInt8 = 0
        try require(recv(fd, &extra, 1, 0) == 0)
        print("PASS host: two independently authenticated live receipts")
    }
}
