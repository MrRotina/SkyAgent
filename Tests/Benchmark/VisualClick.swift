import AppKit
import SkyAgentActions
import SkyAgentCapture
import SkyAgentCore

private enum ClickFailure: Error { case target, frame, receipt, cleanup, command, timeout }

@MainActor func visualClick() async -> Never {
    let args = CommandLine.arguments
    guard args.count == 3, args[1] == "--visual-click",
          ["cover","blur","expired","stop","--confirm-once"].contains(args[2]) else { exit(2) }
    let mode = args[2] == "--confirm-once" ? "commit" : args[2]
    let child = Process(), request = Pipe(), response = Pipe()
    child.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("ClickTarget")
    child.standardInput = request
    child.standardOutput = response
    let capture = MacScreenCapture()
    let fd = response.fileHandleForReading.fileDescriptor
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    func receive() async throws -> [String] {
        var data = [UInt8]()
        for _ in 0..<150 {
            try await Task.sleep(nanoseconds: 20_000_000)
            var byte: UInt8 = 0
            while data.count < 160 && read(fd, &byte, 1) == 1 {
                if byte == 10 { return String(decoding: data, as: UTF8.self).split(separator: " ").map(String.init) }
                data.append(byte)
            }
            if !child.isRunning { throw ClickFailure.target }
        }
        throw ClickFailure.timeout
    }
    var status: Int32 = 1
    var consumed = false
    do {
        try child.run()
        let ready = try await receive()
        guard ready.count == 4, let generation = UUID(uuidString: ready[0]),
              let number = Int(ready[1]), number > 0, let x = Int(ready[2]), let y = Int(ready[3])
        else { throw ClickFailure.target }
        let rect = CGRect(x: x, y: y, width: 640, height: 360)
        let id = "window:\(child.processIdentifier):\(number)"
        guard let source = try await capture.sources().first(where: { $0.id == id }), child.isRunning
        else { throw ClickFailure.target }
        try await capture.start(configuration: CaptureConfiguration(framesPerSecond: 15, maximumWidth: 640), source: source)
        for _ in 0..<60 where capture.metrics().receivedFrames == 0 { try await Task.sleep(nanoseconds: 25_000_000) }
        guard let frame = capture.takeLatestFrame() else { throw ClickFailure.frame }
        let point = try ClickTargetProof.centroid(frame.image, rect: rect, blue: false)
        if mode == "expired" { try await Task.sleep(nanoseconds: 1_100_000_000) }
        @MainActor func permits(_ generation: String) -> Bool {
            !consumed && generation == ready[0] && child.isRunning && source.id == id &&
            NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier &&
            NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == number &&
            (0...1).contains(Date().timeIntervalSince(frame.capturedAt))
        }
        guard !permits(UUID().uuidString), mode == "expired" ? !permits(ready[0]) : permits(ready[0])
        else { throw ClickFailure.command }
        let ticket = UUID()
        var proof = ClickTargetProofGate(mode: .localWindow, generation: generation, approval: ticket,
            sourceID: source.id, rect: rect, point: point, submitted: Date(), sequence: frame.receivedUptime.bitPattern)
        consumed = true
        let command = "\(ready[0]) \(number) \(frame.capturedAt.timeIntervalSince1970) \(point.x) \(point.y) \(mode)\n"
        try request.fileHandleForWriting.write(contentsOf: Data(command.utf8))
        let reply = try await receive()
        guard !permits(ready[0]) else { throw ClickFailure.command }
        proof.receive(Data((reply.joined(separator: " ") + "\n").utf8), for: ticket, at: Date())
        if mode == "commit" {
            guard proof.state == .visual else { throw ClickFailure.receipt }
            print("ACK one down and one up")
            fflush(stdout)
            for _ in 0..<50 where proof.state == .visual {
                try await Task.sleep(nanoseconds: 25_000_000)
                guard child.isRunning, !Task.isCancelled else { proof.stop(); throw ClickFailure.target }
                guard let after = capture.takeLatestFrame() else { continue }
                proof.observe(after.image, source: id, generation: generation,
                    sequence: after.receivedUptime.bitPattern, captured: after.capturedAt, now: Date(), rect: rect)
            }
            guard proof.state == .verified else { throw ClickFailure.receipt }
        } else {
            guard proof.state == .denied else { throw ClickFailure.receipt }
        }
        try await capture.stop()
        let count = capture.metrics().receivedFrames
        try await Task.sleep(nanoseconds: 150_000_000)
        guard capture.takeLatestFrame() == nil, capture.metrics().receivedFrames == count else { throw ClickFailure.cleanup }
        status = 0
    } catch {
        print("FAIL", mode, (error as? ClickFailure).map { String(describing: $0) } ?? "capture or pipe", "consumed", consumed)
        do { try await capture.stop() } catch { print("FAIL cleanup") }
    }
    request.fileHandleForWriting.closeFile()
    for _ in 0..<20 where child.isRunning { try? await Task.sleep(nanoseconds: 50_000_000) }
    if child.isRunning { child.terminate(); status = 1 }
    if child.processIdentifier > 0 {
        child.waitUntilExit()
        if child.terminationStatus != 0 { print("target exit", child.terminationStatus); status = 1 }
    }
    if status == 0 { print("PASS", mode, "receipt, replay blocked, capture stopped") }
    exit(status)
}
