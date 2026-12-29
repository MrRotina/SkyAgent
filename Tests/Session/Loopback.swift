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

@MainActor private final class WaitingPeer: SessionProvider {
    var client: Int32
    var waiting = false
    var calls = 0
    init(_ fd: Int32) { client = fd }
    func evaluate(_ turn: Turn) async throws -> Receipt {
        calls += 1
        defer { waiting = false }
        var byte: UInt8 = 0
        while true {
            try Task.checkCancellation()
            let n = recv(client, &byte, 1, MSG_DONTWAIT)
            if n == 1 && byte == 42 {
                return Receipt(turn: turn, verified: true, outcome: .expected(turn))
            }
            if n == 0 { throw SessionFailure.offline }
            guard n == -1 && errno == EAGAIN else { throw SessionFailure.invalid }
            waiting = true
            try await Task.sleep(nanoseconds: 1_000_000)
        }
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
            let session = Session(provider: provider, timeoutMS: 2000)
            session.plan(.inspect)
            await session.awaitPlan()
            let initial = session.planID
            session.confirm(initial)
            precondition(session.next())
            while !provider.waiting { try await Task.sleep(nanoseconds: 100_000) }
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
                var ack: UInt8 = 42
                precondition(send(newPeer, &ack, 1, 0) == 1)
                while session.phase == .pending { try await Task.sleep(nanoseconds: 100_000) }
                precondition(session.phase == .ready && session.completed == 1 && provider.calls == 2)
                print("PASS new TCP connection, stale approval refused, one reviewed step")
            }
            print("PASS", stop ? "stop-to-drain" : "TCP-FIN-to-disconnected", elapsed, "ns, no replay")
        }
    }
}
