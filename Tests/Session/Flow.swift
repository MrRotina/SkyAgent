import Darwin
import Foundation

private func envelope(_ sample: ObservationFlow.Sample) -> String {
    ["OBS", sample.generation.uuidString, sample.epoch.uuidString, String(sample.sequence),
     String(sample.changes)].joined(separator: "|")
}

private func serve() async throws {
    let socket = Wire(fd: STDIN_FILENO)
    let deadline = now() + 5_000_000_000
    var previous = 0
    var identity: [Substring]?
    while true {
        let body = try await socket.receive(until: deadline)
        let parts = body.split(separator: "|")
        guard parts.count == 5, parts[0] == "OBS", let seq = Int(parts[3]), seq > previous,
              parts[4] == String(seq % 65) else { throw SessionFailure.invalid }
        let pair = Array(parts[1...2])
        guard identity == nil || pair == identity else { throw SessionFailure.invalid }
        identity = pair
        previous = seq
        if seq == 121 {
            try socket.sendFrame("BUSY|" + body)
            let stop = try await socket.receive(until: deadline)
            guard stop == "STOP|" + body else { throw SessionFailure.invalid }
            try socket.sendFrame("OK|" + body)
            try socket.sendFrame("STOPPED|" + body)
            return
        }
        try await Task.sleep(nanoseconds: 30_000_000)
        try socket.sendFrame("OK|" + body)
    }
}

@main @MainActor enum FlowChecks {
    static func boundaries() {
        let epoch = UUID()
        var time = Date(timeIntervalSince1970: 500)
        let flow = ObservationFlow(epoch: epoch, clock: { time })
        func offer(_ offset: Double) -> Bool {
            flow.offer(SyntheticReading(epoch: epoch, timestamp: time.addingTimeInterval(offset), changes: 1),
                       generation: flow.generation)
        }
        precondition(!offer(1) && !offer(-3) && offer(-2) && !offer(-2))
        time.addTimeInterval(0.01)
        precondition(flow.take() == nil && offer(0))
        let first = flow.take()!
        time.addTimeInterval(3)
        precondition(!flow.finish(first) && flow.expired == 4 && flow.accepted == 0)
        let sample = SyntheticReading(epoch: epoch, timestamp: time, changes: 1)
        precondition(!flow.offer(sample, generation: UUID()))
        precondition(!flow.offer(.init(epoch: UUID(), timestamp: time, changes: 1), generation: flow.generation))
        flow.stop()
        let next = ObservationFlow(epoch: epoch, clock: { time })
        precondition(!next.offer(sample, generation: flow.generation))
        precondition(next.offer(sample, generation: next.generation))
        let current = next.take()!
        precondition(!next.finish(first) && next.finish(current) && !next.finish(current))
        print("PASS expiry at offer, dispatch and reply, duplicate and epoch/generation isolation")
    }

    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        alarm(8)
        if CommandLine.arguments.dropFirst().first == "--flow" { try await serve(); return }
        boundaries()
        let (socket, child) = try launchChild(["--flow"])
        defer { close(socket.fd) }
        let epoch = UUID()
        let flow = ObservationFlow(epoch: epoch)
        let deadline = now() + 5_000_000_000
        func offer(_ n: Int) {
            precondition(flow.offer(.init(epoch: epoch, timestamp: Date(), changes: n % 65),
                                    generation: flow.generation))
        }
        let worker = Task { @MainActor in
            var last: UInt64 = 0
            while last < 120 {
                guard let sample = flow.take() else {
                    try await Task.sleep(nanoseconds: 500_000)
                    continue
                }
                let body = envelope(sample)
                try socket.sendFrame(body)
                let reply = try await socket.receive(until: deadline)
                precondition(reply == "OK|" + body && flow.finish(sample))
                last = sample.sequence
            }
        }
        for n in 1...120 {
            offer(n)
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        try await worker.value
        precondition(flow.accepted + flow.overwritten == 120 && flow.overwritten > 0 && flow.expired == 0)
        print("PASS offered 120, accepted", flow.accepted, "overwritten", flow.overwritten, "final 120")
        offer(121)
        let active = flow.take()!
        let body = envelope(active)
        try socket.sendFrame(body)
        let busy = try await socket.receive(until: deadline)
        precondition(busy == "BUSY|" + body)
        for n in 122...141 {
            try await Task.sleep(nanoseconds: 100_000)
            offer(n)
        }
        precondition(flow.waiting?.sequence == 141 && flow.take() == nil)
        let count = flow.accepted
        let start = now()
        flow.stop()
        let local = now() - start
        precondition(flow.active == nil && flow.waiting == nil && flow.take() == nil)
        precondition(!flow.offer(.init(epoch: epoch, timestamp: Date(), changes: 1), generation: flow.generation))
        try socket.sendFrame("STOP|" + body)
        let late = try await socket.receive(until: deadline)
        precondition(late == "OK|" + body && !flow.finish(active))
        let ack = try await socket.receive(until: deadline)
        let elapsed = now() - start
        child.waitUntilExit()
        precondition(child.terminationStatus == 0 && ack == "STOPPED|" + body && flow.accepted == count)
        print("PASS late reply refused, stop local ns", local, "through fixture ACK ns", elapsed)
    }
}
