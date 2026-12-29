import AppKit
import SkyAgentActions
import SkyAgentCapture
import SkyAgentCore

private enum ClickFailure: Error { case target, frame, receipt, cleanup, command, timeout }

private func centroid(_ image: CGImage, rect: CGRect, blue: Bool) throws -> CGPoint {
    let w = image.width, h = image.height
    guard w == 640, h == 360, let context = CGContext(data: nil, width: w, height: h,
        bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ClickFailure.frame }
    context.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
    let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
    var sum = CGPoint.zero, count = 0
    var left = w, right = 0, top = h, bottom = 0
    for y in 0..<h {
        for x in 0..<w {
            let i = (y*w+x)*4
            guard bytes[i+(blue ? 2 : 0)] > 175, bytes[i+1] < 100, bytes[i+(blue ? 0 : 2)] < 110 else { continue }
            guard let hit = ProbeMapping.pixelCenter(x: x, y: y, pixels: CGSize(width: w, height: h), rect: rect)
            else { throw ClickFailure.frame }
            sum.x += hit.x
            sum.y += hit.y
            count += 1
            left = min(left,x)
            right = max(right,x)
            top = min(top,y)
            bottom = max(bottom,y)
        }
    }
    guard (480...650).contains(count), (21...25).contains(right-left), (21...25).contains(bottom-top)
    else { throw ClickFailure.frame }
    return CGPoint(x: sum.x/CGFloat(count), y: sum.y/CGFloat(count))
}

// Directly spawned tools can inherit the launcher's TCC context. Require the
// independent application result as well, before opening any capture or target.
private func independentPermission() async -> Bool {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let output = folder.appendingPathComponent("status")
    let controller = Bundle.main.bundleURL.deletingLastPathComponent()
        .appendingPathComponent("SkyAgentPressController.app")
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer {
            try? FileManager.default.removeItem(at: output)
            try? FileManager.default.removeItem(at: folder)
        }
        guard FileManager.default.createFile(atPath: output.path, contents: Data(),
                                             attributes: [.posixPermissions: 0o600]) else { return false }
        let launch = Process()
        launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        launch.arguments = ["-n", "-W", "--stdout", output.path, controller.path, "--args", "--preflight"]
        try launch.run()
        for _ in 0..<120 where launch.isRunning { try await Task.sleep(nanoseconds: 50_000_000) }
        if launch.isRunning { launch.terminate(); return false }
        guard launch.terminationStatus == 0 else { return false }
        let result = try String(contentsOf: output, encoding: .utf8)
        return result == "AX true post true\n"
    } catch { return false }
}

@MainActor func visualClick() async -> Never {
    let args = CommandLine.arguments
    guard args.count == 3, args[1] == "--visual-click",
          ["--pid-preflight","--pid-confirm-once","simulate","inspect","cover","blur","expired","stop","--confirm-once"].contains(args[2]) else { exit(2) }
    let mode = args[2] == "--pid-confirm-once" ? "pid" : (args[2] == "--confirm-once" ? "commit" : args[2])
    if mode == "pid" || mode == "--pid-preflight" {
        let allowed = await independentPermission()
        guard allowed else { print("BLOCKED independent controller permission or launch"); exit(3) }
        if mode == "--pid-preflight" { print("PASS independent controller preflight only"); exit(0) }
    }
    let child = Process(), request = Pipe(), response = Pipe()
    child.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("ClickTarget")
    if mode == "inspect" { child.arguments = ["--check-only"] }
    if mode == "pid" { child.arguments = ["--pid-once"] }
    if mode == "simulate" { child.arguments = ["--pid-simulate"] }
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
        guard ready.count == 4, UUID(uuidString: ready[0]) != nil,
              let number = Int(ready[1]), number > 0, let x = Int(ready[2]), let y = Int(ready[3])
        else { throw ClickFailure.target }
        let rect = CGRect(x: x, y: y, width: 640, height: 360)
        let id = "window:\(child.processIdentifier):\(number)"
        guard let source = try await capture.sources().first(where: { $0.id == id }), child.isRunning
        else { throw ClickFailure.target }
        try await capture.start(configuration: CaptureConfiguration(framesPerSecond: 15, maximumWidth: 640), source: source)
        for _ in 0..<60 where capture.metrics().receivedFrames == 0 { try await Task.sleep(nanoseconds: 25_000_000) }
        guard let frame = capture.takeLatestFrame() else { throw ClickFailure.frame }
        let point = try centroid(frame.image, rect: rect, blue: false)
        if mode == "inspect" {
            guard NSScreen.screens.count == 1, let screen = NSScreen.screens.first,
                  screen.frame.origin == .zero, screen.backingScaleFactor == 2,
                  let tag = UUID(uuidString: ready[0]) else { throw ClickFailure.target }
            @MainActor func check() async throws -> PIDCheck.State {
                guard child.isRunning, source.id == id else { throw ClickFailure.target }
                let query = "\(ready[0]) \(number) \(frame.capturedAt.timeIntervalSince1970) \(point.x) \(point.y) inspect\n"
                try request.fileHandleForWriting.write(contentsOf: Data(query.utf8))
                let reply = try await receive()
                guard reply == [ready[0], ready[1], "CHECK", "0", "0"] else { throw ClickFailure.receipt }
                return PIDCheck.State(pid: child.processIdentifier, window: number, generation: tag,
                    frame: frame.capturedAt, rect: rect, point: point,
                    foreground: NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier,
                    ownsPoint: NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == number,
                    active: child.isRunning, controllerTrusted: false, targetVerified: false)
            }
            let first = try await check()
            let second = try await check()
            var locked = PIDCheck(first)
            guard first == second, first.active, first.foreground, first.ownsPoint,
                  !locked.rehearse(first: first, second: second, now: Date(), primaryHeight: screen.frame.height),
                  PIDCheck.regression(second, height: screen.frame.height) else { throw ClickFailure.command }
            print("PASS two fixture checks, 12 injected faults at both checks, expiry and replay, unposted pair")
        } else {
            if mode == "expired" { try await Task.sleep(nanoseconds: 1_100_000_000) }
            @MainActor func permits(_ generation: String) -> Bool {
                !consumed && generation == ready[0] && child.isRunning && source.id == id &&
                NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier &&
                NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == number &&
                (0...1).contains(Date().timeIntervalSince(frame.capturedAt))
            }
            guard !permits(UUID().uuidString), mode == "expired" ? !permits(ready[0]) : permits(ready[0])
            else { throw ClickFailure.command }
            consumed = true
            let command = "\(ready[0]) \(number) \(frame.capturedAt.timeIntervalSince1970) \(point.x) \(point.y) \(mode)\n"
            try request.fileHandleForWriting.write(contentsOf: Data(command.utf8))
            let reply = try await receive()
            guard !permits(ready[0]) else { throw ClickFailure.command }
            if mode == "commit" || mode == "pid" {
                guard reply == [ready[0],"MARK","1","1"] else { throw ClickFailure.receipt }
                print("ACK one down and one up")
                fflush(stdout)
                var verified = false
                for _ in 0..<50 {
                    try await Task.sleep(nanoseconds: 25_000_000)
                    guard let after = capture.takeLatestFrame(), after.capturedAt > frame.capturedAt,
                          let mark = try? centroid(after.image, rect: rect, blue: true) else { continue }
                    verified = abs(mark.x-point.x) <= 1 && abs(mark.y-point.y) <= 1
                    break
                }
                guard verified else { throw ClickFailure.receipt }
            } else {
                guard reply == [ready[0],mode == "simulate" ? "SIMULATED" : "DENIED","0","0"] else { throw ClickFailure.receipt }
            }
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
