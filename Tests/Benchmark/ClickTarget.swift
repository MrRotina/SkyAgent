import AppKit
import Security

// Validate the live host against its sealed benchmark bundle and use only
// the controller pin inside that bundle. No identity supplied on the pipe.
private func authorizedPeer(_ pid: pid_t, bundle: URL, expected: String, digest: String? = nil) -> Bool {
    let flags = SecCSFlags(rawValue: 0)
    var disk: SecStaticCode?
    var guest: SecCode?
    var info: CFDictionary?
    var requirement: SecRequirement?
    guard pid > 1, bundle.resolvingSymlinksInPath() == bundle,
          SecStaticCodeCreateWithPath(bundle as CFURL, flags, &disk) == errSecSuccess,
          let disk = disk, SecStaticCodeCheckValidity(disk, flags, nil) == errSecSuccess,
          SecCodeCopySigningInformation(disk, flags, &info) == errSecSuccess,
          let fields = info as? [String: Any],
          let hash = fields[kSecCodeInfoUnique as String] as? Data, hash.count == 20,
          SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid as String: pid] as CFDictionary,
                                         flags, &guest) == errSecSuccess, let guest = guest else { return false }
    let hex = hash.map { String(format: "%02x", $0) }.joined()
    let rule = "identifier \"" + expected + "\" and cdhash H\"" + hex + "\""
    guard digest == nil || digest == hex,
          SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
          let requirement = requirement else { return false }
    return SecCodeCheckValidity(guest, flags, requirement) == errSecSuccess
}

private final class FixtureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class TargetView: NSView {
    let center = CGPoint(x: Int.random(in: 80...560), y: Int.random(in: 60...300))
    var expected: NSEvent?
    var sender: pid_t?
    var token: Int64?
    var stillValid: (@MainActor () -> Bool)?
    private func matches(_ event: NSEvent) -> Bool {
        if let expected = expected { return event === expected }
        guard let sender = sender, let token = token, let cg = event.cgEvent,
              event.window === window, stillValid?() == true else { return false }
        return cg.getIntegerValueField(.eventSourceUnixProcessID) == Int64(sender) &&
            cg.getIntegerValueField(.eventSourceUserData) == token
    }
    var down = 0, up = 0
    var invalid = false
    var pulse = false
    var marker: CGRect { CGRect(x: center.x-12, y: center.y-12, width: 24, height: 24) }
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ rect: CGRect) {
        NSColor.black.setFill()
        bounds.fill()
        (up == 0 ? NSColor.red : NSColor.blue).setFill()
        marker.fill()
        if pulse {
            NSColor(white: 0.3, alpha: 1).setFill()
            CGRect(x: 4, y: 4, width: 8, height: 8).fill()
        }
    }
    override func resignFirstResponder() -> Bool {
        invalid = true
        return super.resignFirstResponder()
    }
    override func mouseDown(with event: NSEvent) {
        guard matches(event), down == 0, marker.contains(convert(event.locationInWindow, from: nil)) else {
            invalid = true
            return
        }
        down += 1
    }
    override func mouseUp(with event: NSEvent) {
        guard matches(event), down == 1, up == 0,
              marker.contains(convert(event.locationInWindow, from: nil)) else { invalid = true; return }
        up += 1
        display()
    }
    @objc func revoke(_ note: Notification) { invalid = true }
}

@main @MainActor enum ClickTarget {
    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        guard let area = NSScreen.main?.visibleFrame, area.width > 700, area.height > 400 else { exit(2) }
        let rect = CGRect(x: floor(area.midX)-320, y: floor(area.midY)-180, width: 640, height: 360)
        let w = FixtureWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        w.title = "SkyAgent Synthetic Click"
        w.hasShadow = false
        let view = TargetView(frame: CGRect(origin: .zero, size: rect.size))
        w.contentView = view
        let cover = NSWindow(contentRect: CGRect(x: 0,y: 0,width: 64,height: 64),
                             styleMask: .borderless, backing: .buffered, defer: false)
        let parent = getppid()
        alarm(12)
        DispatchQueue.main.async {
            app.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            _ = w.makeFirstResponder(view)
            view.display()
        }
        Task { @MainActor in
            try await Task.sleep(nanoseconds: 500_000_000)
            guard app.isActive, w.isKeyWindow, w.firstResponder === view, !view.invalid,
                  w.frame == rect, w.backingScaleFactor == 2 else { exit(3) }
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                         NSWindow.didResignKeyNotification, NSWindow.didChangeBackingPropertiesNotification,
                         NSWindow.didChangeScreenNotification, NSWindow.willCloseNotification] {
                NotificationCenter.default.addObserver(view, selector: #selector(TargetView.revoke(_:)),
                                                       name: name, object: w)
            }
            let generation = UUID().uuidString
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            // ScreenCaptureKit may suppress unchanged frames. A neutral corner
            // heartbeat cannot provide red/blue proof or alter the receipt.
            if CommandLine.arguments.dropFirst().first?.hasPrefix("--pid-") == true {
                Task { @MainActor in
                    while getppid() == parent, !view.invalid, ProcessInfo.processInfo.systemUptime < deadline {
                        view.pulse.toggle()
                        view.needsDisplay = true
                        try await Task.sleep(nanoseconds: 150_000_000)
                    }
                }
            }
            let number = w.windowNumber
            print(generation, number, Int(rect.minX), Int(rect.minY))
            fflush(stdout)
            _ = fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK)
            var bytes = [UInt8]()
            while ProcessInfo.processInfo.systemUptime < deadline && getppid() == parent && bytes.count < 160 {
                var byte: UInt8 = 0
                let n = read(STDIN_FILENO, &byte, 1)
                if n == 0 { exit(0) }
                if n < 0 { try await Task.sleep(nanoseconds: 5_000_000); continue }
                if byte != 10 { bytes.append(byte); continue }
                let fields = String(decoding: bytes, as: UTF8.self).split(separator: " ")
                let paired = CommandLine.arguments.dropFirst().first?.hasPrefix("--pid-") == true
                guard fields.count == (paired ? 7 : 6), fields[0] == generation, Int(fields[1]) == number,
                      let stamp = Double(fields[2]), let x = Double(fields[3]), let y = Double(fields[4]),
                      x.isFinite, y.isFinite else { exit(4) }
                let screen = CGPoint(x: x,y: y)
                let local = w.convertPoint(fromScreen: screen)
                let mode = fields[5]
                if CommandLine.arguments.dropFirst().first == "--check-only" {
                    guard mode == "inspect", view.down == 0, view.up == 0, !view.invalid,
                          app.isActive, w.isKeyWindow, w.firstResponder === view,
                          w.windowNumber == number, w.frame == rect, w.backingScaleFactor == 2,
                          (0...1).contains(Date().timeIntervalSince1970 - stamp),
                          abs(local.x - view.center.x) <= 1, abs(local.y - view.center.y) <= 1,
                          NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == number,
                          view.hitTest(local) === view else { exit(10) }
                    print(generation, number, "CHECK", 0, 0)
                    fflush(stdout)
                    bytes.removeAll()
                    continue
                }
                if mode == "cover" {
                    cover.setFrameOrigin(CGPoint(x: x-32, y: y-32))
                    cover.orderFrontRegardless()
                    try await Task.sleep(nanoseconds: 100_000_000)
                } else if mode == "blur" {
                    _ = w.makeFirstResponder(nil)
                } else if mode == "stop" { view.invalid = true }
                if mode == "cover" && NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) != cover.windowNumber { exit(9) }
                if mode == "blur" && w.firstResponder === view { exit(9) }
                @MainActor func valid() -> Bool {
                    !view.invalid && getppid() == parent && ProcessInfo.processInfo.systemUptime < deadline &&
                    (0...1).contains(Date().timeIntervalSince1970 - stamp) && app.isActive && w.isKeyWindow &&
                    w.isVisible && w.firstResponder === view && w.contentView === view &&
                    w.windowNumber == number && w.frame == rect && w.backingScaleFactor == 2 &&
                    abs(local.x - view.center.x) <= 1 && abs(local.y - view.center.y) <= 1 &&
                    NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == number &&
                    view.hitTest(local) === view
                }
                if let flag = CommandLine.arguments.dropFirst().first, flag.hasPrefix("--pid-") {
                    let mock = flag == "--pid-simulate"
                    guard (flag == "--pid-once" && ClickTargetPolicy.nativeEnabled) || mock,
                          let approval = UUID(uuidString: String(fields[6])), approval.uuidString == fields[6],
                          mode == (mock ? "simulate" : "pid"),
                          valid(), view.down == 0, view.up == 0, let host = NSRunningApplication(processIdentifier: parent),
                          host.bundleIdentifier == "com.skyagent.local", let bundle = host.bundleURL,
                          bundle.lastPathComponent == "SkyAgent.app", bundle.deletingLastPathComponent().lastPathComponent == "Benchmark",
                          authorizedPeer(parent, bundle: bundle, expected: "com.skyagent.local"),
                          let pins = try? String(contentsOf: bundle.appendingPathComponent("Contents/Resources/ControllerPair.txt"),
                                                 encoding: .utf8).components(separatedBy: "\n"),
                          pins.count == 3, pins[2].isEmpty,
                          bundle.appendingPathComponent("Contents/MacOS/ClickTarget").standardizedFileURL ==
                            Bundle.main.executableURL?.standardizedFileURL else { exit(11) }
                    let controller = Process(), input = Pipe(), output = Pipe()
                    let peer = bundle.deletingLastPathComponent().appendingPathComponent("SkyAgentPressController.app")
                    controller.executableURL = peer.appendingPathComponent("Contents/MacOS/SkyAgentPressController")
                    controller.arguments = [mock ? "--simulate" : "--once"]
                    controller.standardInput = input
                    controller.standardOutput = output
                    let token = Int64.random(in: 1...Int64.max)
                    let line = "\(generation) \(number) \(stamp) \(x) \(y) \(rect.minX) \(rect.minY) \(token) \(approval.uuidString) "
                    let proof = generation + " " + approval.uuidString + " "
                    let fd = output.fileHandleForReading.fileDescriptor
                    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
                    @MainActor func response() async -> String {
                        var data = [UInt8]()
                        for _ in 0..<100 {
                            var byte: UInt8 = 0
                            while data.count < 96 && read(fd, &byte, 1) == 1 {
                                if byte == 10 { return String(decoding: data, as: UTF8.self) }
                                data.append(byte)
                            }
                            try? await Task.sleep(nanoseconds: 5_000_000)
                        }
                        return ""
                    }
                    do {
                        try controller.run()
                        guard authorizedPeer(controller.processIdentifier, bundle: peer,
                                             expected: "com.skyagent.presscontroller", digest: pins[1]),
                              valid(), controller.isRunning else { exit(12) }
                        try input.fileHandleForWriting.write(contentsOf: Data((line + "PREPARE\n").utf8))
                        guard await response() == proof + "ARMED", valid(), controller.isRunning else {
                            if !controller.isRunning { exit(20 + controller.terminationStatus) }
                            exit(12)
                        }
                        // No final controller command until the host confirms the same review.
                        print(generation, approval.uuidString, "ARMED")
                        fflush(stdout)
                        var handshake = Data()
                        let consentDeadline = ProcessInfo.processInfo.systemUptime + 0.4
                        while valid(), controller.isRunning, ProcessInfo.processInfo.systemUptime < consentDeadline,
                              handshake.count < 100 {
                            var next: UInt8 = 0
                            let result = read(STDIN_FILENO, &next, 1)
                            if result == 0 { break }
                            if result < 0 {
                                guard errno == EAGAIN || errno == EINTR else { break }
                                try await Task.sleep(nanoseconds: 3_000_000)
                                continue
                            }
                            handshake.append(next)
                            if next == 10 { break }
                        }
                        guard valid(), controller.isRunning,
                              handshake == Data("\(generation) \(approval.uuidString) CONFIRM\n".utf8) else {
                            try? input.fileHandleForWriting.close()
                            exit(12)
                        }
                        if !mock {
                            view.sender = controller.processIdentifier
                            view.token = token
                            view.stillValid = valid
                        }
                        // Validate both live peers again after waiting for operator consent.
                        // Then check cancellation and geometry last, before COMMIT.
                        guard getppid() == parent,
                              authorizedPeer(parent, bundle: bundle, expected: "com.skyagent.local"),
                              authorizedPeer(controller.processIdentifier, bundle: peer,
                                             expected: "com.skyagent.presscontroller", digest: pins[1])
                        else { exit(12) }
                        // Reject EOF (host cancelled) and extra bytes before consuming consent.
                        var extra: UInt8 = 0
                        guard read(STDIN_FILENO, &extra, 1) < 0, errno == EAGAIN,
                              controller.isRunning, valid() else { exit(12) }
                        try input.fileHandleForWriting.write(contentsOf: Data((line + "COMMIT\n").utf8))
                        input.fileHandleForWriting.closeFile()
                        guard await response() == proof + (mock ? "SIMULATED" : "SUBMITTED") else { exit(13) }
                        for _ in 0..<60 where controller.isRunning || (!mock && view.up == 0) {
                            try await Task.sleep(nanoseconds: 5_000_000)
                        }
                        view.stillValid = nil
                        view.token = nil
                        guard !controller.isRunning, controller.terminationStatus == 0, !view.invalid,
                              view.down == (mock ? 0 : 1), view.up == view.down else { exit(14) }
                        print(generation, approval.uuidString, mock ? "SIMULATED" : "MARK", view.down, view.up)
                    } catch { exit(15) }
                } else if mode != "commit" {
                    guard !valid(), view.down == 0, view.up == 0 else { exit(5) }
                    print(generation, "DENIED", 0, 0)
                } else {
                    // One command only. Events are synchronous, local to this exact window.
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        guard valid(), let event = NSEvent.mouseEvent(with: type, location: local,
                            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
                        else { exit(6) }
                        view.expected = event
                        w.sendEvent(event)
                        view.expected = nil
                    }
                    guard !view.invalid, view.down == 1, view.up == 1 else { exit(7) }
                    print(generation, "MARK", view.down, view.up)
                }
                fflush(stdout)
                // No second dispatch. Only EOF is expected after the acknowledgement.
                while getppid() == parent && ProcessInfo.processInfo.systemUptime < deadline {
                    if read(STDIN_FILENO, &byte, 1) >= 0 { break }
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                exit(0)
            }
            exit(8)
        }
        app.run()
    }
}
