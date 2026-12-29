import Foundation
import Darwin

// Test-only TCP pair. Never listen on a LAN interface or accept a host argument.
private func pair() -> (Int32, Int32) {
    let listener = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(listener) }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    var size = socklen_t(addr.sin_len)
    return withUnsafeMutablePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
            precondition(bind(listener, address, size) == 0 && listen(listener, 1) == 0)
            precondition(getsockname(listener, address, &size) == 0)
            let client = socket(AF_INET, SOCK_STREAM, 0)
            precondition(connect(client, address, size) == 0)
            let peer = accept(listener, nil, nil)
            precondition(peer >= 0)
            return (client, peer)
        }
    }
}

// Single outstanding step. One length byte, then an exact versioned ASCII body.
// The test peer acknowledges only receipt. No remote action or result is decoded.
private func writeBytes(_ fd: Int32, _ bytes: [UInt8]) async throws {
    var offset = 0
    while offset < bytes.count {
        try Task.checkCancellation()
        let n = bytes.withUnsafeBytes {
            send(fd, $0.baseAddress!.advanced(by: offset), bytes.count - offset, MSG_DONTWAIT)
        }
        if n > 0 { offset += n }
        else if n < 0 && (errno == EAGAIN || errno == EINTR) {
            try await Task.sleep(nanoseconds: 500_000)
        } else { throw SessionFailure.offline }
    }
}

private func readByte(_ fd: Int32) async throws -> UInt8 {
    var byte: UInt8 = 0
    while true {
        try Task.checkCancellation()
        let n = recv(fd, &byte, 1, MSG_DONTWAIT)
        if n == 1 { return byte }
        guard n < 0 && (errno == EAGAIN || errno == EINTR) else { throw SessionFailure.offline }
        try await Task.sleep(nanoseconds: 500_000)
    }
}

private func readPacket(_ fd: Int32) async throws -> [UInt8] {
    let count = Int(try await readByte(fd))
    guard (1...128).contains(count) else { throw SessionFailure.invalid }
    var body: [UInt8] = []
    for _ in 0..<count { body.append(try await readByte(fd)) }
    return body
}

@MainActor private final class WaitingPeer: SessionTransport {
    var client: Int32
    var waiting = false
    var calls = 0
    init(_ fd: Int32) { client = fd }
    func exchange(_ packet: SessionPacket<Turn>) async throws -> SessionPacket<Receipt> {
        calls += 1
        defer { waiting = false }
        let turn = packet.value
        let fields = ["1", packet.generation.uuidString, turn.id.uuidString, turn.goal.rawValue,
                      String(turn.index), turn.step.rawValue, turn.changes.map(String.init) ?? "-"]
        let body = Array(fields.joined(separator: "|").utf8)
        guard body.count <= 128 else { throw SessionFailure.invalid }
        try await writeBytes(client, [UInt8(body.count)] + body)
        waiting = true
        guard try await readPacket(client) == body else { throw SessionFailure.invalid }
        let receipt = Receipt(turn: turn, verified: true, outcome: .expected(turn))
        return SessionPacket(generation: packet.generation, value: receipt)
    }
}

@main @MainActor enum Loopback {
    static func main() async throws {
        alarm(8)
        defer { alarm(0) }
        for stop in [false, true] {
            let (client, peer) = pair()
            defer { close(peer); close(client) }
            let provider = WaitingPeer(client)
            let session = Session(transport: provider, timeoutMS: 2000)
            session.plan(.inspect)
            await session.awaitPlan()
            let initial = session.planID
            session.confirm(initial)
            precondition(session.next())
            while !provider.waiting { try await Task.sleep(nanoseconds: 100_000) }
            let previous = try await readPacket(peer)
            let start = DispatchTime.now().uptimeNanoseconds
            if stop { session.stop() }
            else { precondition(shutdown(peer, SHUT_WR) == 0) }
            while provider.waiting || session.phase == .pending || session.draining {
                try await Task.sleep(nanoseconds: 100_000)
            }
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            precondition(session.phase == (stop ? .stopped : .disconnected))
            precondition(!session.next() && session.completed == 0 && provider.calls == 1)
            if !stop {
                let (newClient, newPeer) = pair()
                defer { close(newClient); close(newPeer) }
                provider.client = newClient
                session.connectivity(true)
                session.resume()
                session.confirm(initial)
                precondition(session.phase == .review && !session.next() && provider.calls == 1)
                session.confirm(session.planID)
                precondition(session.next())
                while !provider.waiting { try await Task.sleep(nanoseconds: 100_000) }
                let ack = try await readPacket(newPeer)
                precondition(ack[2..<38] != previous[2..<38] && ack[39..<75] != previous[39..<75])
                try await writeBytes(newPeer, [UInt8(ack.count)] + ack.prefix(8))
                try await Task.sleep(nanoseconds: 2_000_000)
                precondition(session.phase == .pending && session.completed == 0)
                try await writeBytes(newPeer, Array(ack.dropFirst(8)))
                while session.phase == .pending { try await Task.sleep(nanoseconds: 100_000) }
                precondition(session.phase == .ready && session.completed == 1 && provider.calls == 2)
                print("PASS new TCP connection, stale approval refused, one reviewed step")
            }
            print("PASS", stop ? "stop-to-drain" : "TCP-FIN-to-disconnected", elapsed, "ns, no replay")
        }
        for fault in ["generation", "turn", "oversize", "truncated", "replay"] {
            let (client, peer) = pair()
            defer { close(peer); close(client) }
            let session = Session(transport: WaitingPeer(client), timeoutMS: 1000)
            session.plan(.mark)
            await session.awaitPlan()
            session.confirm(session.planID)
            precondition(session.next())
            var body = try await readPacket(peer)
            let first = body
            try await writeBytes(peer, [UInt8(body.count)] + body)
            while session.phase == .pending { try await Task.sleep(nanoseconds: 100_000) }
            precondition(session.completed == 1 && session.next())
            body = try await readPacket(peer)
            switch fault {
            case "oversize": try await writeBytes(peer, [129])
            case "truncated":
                try await writeBytes(peer, [UInt8(body.count), body[0]])
                precondition(shutdown(peer, SHUT_WR) == 0)
            default:
                if fault == "replay" { body = first }
                else {
                    let i = fault == "generation" ? 2 : 39
                    body[i] = body[i] == 65 ? 66 : 65
                }
                try await writeBytes(peer, [UInt8(body.count)] + body)
            }
            while session.phase == .pending { try await Task.sleep(nanoseconds: 100_000) }
            precondition(session.phase == (fault == "truncated" ? .disconnected : .failed))
            precondition(session.completed == 1 && !session.next())
            print("PASS blocked mark", fault)
        }
    }
}
