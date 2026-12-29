import Darwin
import Foundation

// An inherited duplex socket between two copies of this test executable.
// No address, listener, user input, model or production endpoint.
private struct Wire {
    let fd: Int32

    func sendFrame(_ body: String) throws {
        let bytes = Array(body.utf8)
        guard (1...128).contains(bytes.count) else { throw SessionFailure.invalid }
        let frame = [UInt8(bytes.count)] + bytes
        let n = frame.withUnsafeBytes { send(fd, $0.baseAddress!, frame.count, MSG_DONTWAIT) }
        guard n == frame.count else { throw SessionFailure.offline }
    }

    func receive(until deadline: UInt64) async throws -> String {
        var bytes = [UInt8]()
        while DispatchTime.now().uptimeNanoseconds < deadline {
            try Task.checkCancellation()
            var byte: UInt8 = 0
            let n = recv(fd, &byte, 1, MSG_DONTWAIT)
            if n == 1 {
                if bytes.isEmpty && !(1...128).contains(byte) { throw SessionFailure.invalid }
                bytes.append(byte)
                if bytes.count == Int(bytes[0]) + 1 {
                    guard let body = String(bytes: bytes.dropFirst(), encoding: .ascii) else {
                        throw SessionFailure.invalid
                    }
                    return body
                }
            } else if n < 0 && (errno == EAGAIN || errno == EINTR) {
                try await Task.sleep(nanoseconds: 500_000)
            } else { throw SessionFailure.offline }
        }
        throw SessionFailure.offline
    }
}

private func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

private enum Mode: String, CaseIterable {
    case disconnect, acknowledge, stale, silent
    case slow, delayed, dropped, cut, previous, lateStop
}

private func serve(_ mode: Mode, previous: UUID?) async throws {
    let wire = Wire(fd: STDIN_FILENO)
    let deadline = now() + 3_000_000_000
    var generation: Substring?
    var turns = Set<Substring>()
    for index in 0...2 {
        let request = try await wire.receive(until: deadline)
        let parts = request.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 7, parts[0] == "1", UUID(uuidString: String(parts[1])) != nil,
              UUID(uuidString: String(parts[2])) != nil, turns.insert(parts[2]).inserted,
              generation == nil || generation == parts[1], parts[3] == "inspect",
              parts[4] == String(index), parts[5] == (index == 1 ? "classify" : "sample"),
              parts[6] == "-" else { throw SessionFailure.invalid }
        generation = parts[1]
        if mode == .disconnect { return }
        if index < 2 { try wire.sendFrame("OK|" + request); continue }

        if mode == .cut { return }
        if mode == .previous {
            guard let old = previous, old.uuidString != parts[1] else { throw SessionFailure.invalid }
            var stale = parts.map(String.init)
            stale[1] = old.uuidString
            try wire.sendFrame("OK|" + stale.joined(separator: "|"))
            return
        }
        if mode == .slow {
            try await Task.sleep(nanoseconds: 150_000_000)
            try wire.sendFrame("OK|" + request)
            return
        }
        if mode == .delayed || mode == .dropped {
            // Withhold a complete application reply. Only the delayed case delivers it later.
            guard try await wire.receive(until: deadline) == "STOP|" + request else {
                throw SessionFailure.invalid
            }
            if mode == .delayed { try wire.sendFrame("OK|" + request) }
            try wire.sendFrame("STOPPED|" + request)
            return
        }

        let work = Task { () -> Bool in
            do { try await Task.sleep(nanoseconds: 2_000_000_000); return false }
            catch { return Task.isCancelled }
        }
        defer { work.cancel() }
        try wire.sendFrame("BUSY|" + request)
        let stop = try await wire.receive(until: deadline)
        guard stop == "STOP|" + request else { throw SessionFailure.invalid }
        work.cancel()
        guard await work.value else { throw SessionFailure.invalid }
        // Deliberately deliver a late result before the cancellation receipt.
        try wire.sendFrame("OK|" + request)
        switch mode {
        case .acknowledge: try wire.sendFrame("STOPPED|" + request)
        case .stale:
            var changed = parts.map(String.init)
            changed[1] = UUID().uuidString
            try wire.sendFrame("STOPPED|" + changed.joined(separator: "|"))
        case .silent: try await Task.sleep(nanoseconds: 400_000_000)
        case .lateStop:
            try await Task.sleep(nanoseconds: 400_000_000)
            try wire.sendFrame("STOPPED|" + request)
        default: throw SessionFailure.invalid
        }
    }
}

@MainActor private final class Peer: SessionTransport {
    var wire: Wire
    var busy = false
    var calls = 0
    var late = false
    var confirmed = false
    var stopReceipt: String?
    var generations = Set<UUID>()
    init(_ wire: Wire) { self.wire = wire }

    func exchange(_ packet: SessionPacket<Turn>) async throws -> SessionPacket<Receipt> {
        let turn = packet.value
        let request = ["1", packet.generation.uuidString, turn.id.uuidString, turn.goal.rawValue,
                       String(turn.index), turn.step.rawValue, turn.changes.map(String.init) ?? "-"]
            .joined(separator: "|")
        calls += 1
        generations.insert(packet.generation)
        let socket = wire
        try socket.sendFrame(request)
        do {
            let deadline = now() + 1_500_000_000
            let response = try await socket.receive(until: deadline)
            if response == "BUSY|" + request {
                busy = true
                defer { busy = false }
                _ = try await socket.receive(until: deadline)
                throw SessionFailure.invalid
            }
            guard response == "OK|" + request else { throw SessionFailure.invalid }
            return SessionPacket(generation: packet.generation,
                                 value: Receipt(turn: turn, verified: true, outcome: .expected(turn)))
        } catch is CancellationError {
            // A cancelled worker cannot sleep. Keep cleanup bounded and join it before draining.
            await Task { @MainActor in
                let deadline = now() + 250_000_000
                do {
                    stopReceipt = "STOPPED|" + request
                    try socket.sendFrame("STOP|" + request)
                    var reply = try await socket.receive(until: deadline)
                    if reply == "OK|" + request {
                        late = true
                        reply = try await socket.receive(until: deadline)
                    }
                    confirmed = reply == stopReceipt
                } catch { confirmed = false }
            }.value
            throw CancellationError()
        }
    }
}

private func launch(_ mode: Mode, previous: UUID? = nil) throws -> (Wire, Process) {
    var fds: [Int32] = [-1, -1]
    precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["--peer", mode.rawValue, previous?.uuidString ?? "-"]
    child.environment = [:]
    let input = FileHandle(fileDescriptor: fds[1], closeOnDealloc: true)
    child.standardInput = input
    defer { input.closeFile() }
    do { try child.run() } catch { close(fds[0]); throw error }
    return (Wire(fd: fds[0]), child)
}

@main @MainActor enum PeerChecks {
    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        alarm(10)
        defer { alarm(0) }
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--peer",
           let mode = Mode(rawValue: CommandLine.arguments[2]) {
            try await serve(mode, previous: UUID(uuidString: CommandLine.arguments[3]))
            return
        }
        for mode in Mode.allCases where mode != .disconnect {
            let (first, old) = try launch(.disconnect)
            let peer = Peer(first)
            let timeout = mode == .delayed || mode == .dropped ? 350 : 2000
            let session = Session(transport: peer, timeoutMS: timeout)
            session.plan(.inspect, rounds: 2)
            await session.awaitPlan()
            let original = session.planID
            session.confirm(original)
            precondition(session.next())
            while session.phase == .pending { try await Task.sleep(nanoseconds: 500_000) }
            close(first.fd)
            old.waitUntilExit()
            precondition(old.terminationStatus == 0 && session.phase == .disconnected && session.completed == 0)

            let (next, child) = try launch(mode, previous: peer.generations.first)
            defer { close(next.fd) }
            peer.wire = next
            session.connectivity(true)
            session.confirm(original)
            precondition(!session.next() && peer.calls == 1)
            session.confirm(session.planID)
            for count in 1...2 {
                precondition(session.next())
                while session.phase == .pending { try await Task.sleep(nanoseconds: 500_000) }
                precondition(session.completed == count && session.phase == .ready)
            }
            let sent = now()
            precondition(session.next())
            if [.slow, .delayed, .dropped, .previous, .cut].contains(mode) {
                while session.phase == .pending || session.draining {
                    try await Task.sleep(nanoseconds: 500_000)
                }
                let elapsed = now() - sent
                child.waitUntilExit()
                precondition(child.terminationStatus == 0 && peer.calls == 4 && peer.generations.count == 2)
                precondition(session.completed == (mode == .slow ? 3 : 2))
                switch mode {
                case .slow:
                    precondition(session.phase == .ready && elapsed >= 150_000_000)
                case .delayed, .dropped:
                    precondition(session.phase == .timedOut && peer.confirmed && peer.late == (mode == .delayed))
                case .cut: precondition(session.phase == .disconnected)
                case .previous: precondition(session.phase == .failed)
                default: preconditionFailure()
                }
                if mode != .slow { precondition(!session.next()) }
                print("PASS", mode.rawValue, session.phase.rawValue, "third step to drain ns", elapsed)
                session.stop()
                continue
            }
            while !peer.busy && session.phase == .pending { try await Task.sleep(nanoseconds: 500_000) }
            precondition(peer.busy && peer.generations.count == 2)
            let start = now()
            session.stop()
            precondition(session.phase == .stopped && !session.next())
            while session.draining { try await Task.sleep(nanoseconds: 500_000) }
            let elapsed = now() - start
            child.waitUntilExit()
            if mode == .lateStop {
                // The exact receipt arrived after cleanup ended. It must not alter local state.
                let ignored = try await next.receive(until: now() + 100_000_000)
                precondition(ignored == peer.stopReceipt && session.phase == .stopped)
            }
            precondition(child.terminationStatus == 0 && peer.late && peer.confirmed == (mode == .acknowledge))
            precondition(session.completed == 2 && !session.next() && peer.calls == 4)
            print("PASS", mode.rawValue, "confirmed", peer.confirmed, "stop-to-drain ns", elapsed)
        }
    }
}
