import AppKit
import ApplicationServices
import Security

private func pinned(_ pid: pid_t) -> Bool {
    let flags = SecCSFlags(rawValue: 0)
    var requirement: SecRequirement?
    let rule = "identifier \"ClickTarget\" and cdhash H\"\(fixtureHash)\""
    var guest: SecCode?
    guard pid > 1, pid == getppid(),
          SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
          let check = requirement,
          SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid as String: pid] as CFDictionary,
                                         flags, &guest) == errSecSuccess, let code = guest else { return false }
    return SecCodeCheckValidity(code, flags, check) == errSecSuccess
}

private func permitted() -> Bool {
    AXIsProcessTrusted() && CGPreflightPostEventAccess()
}

// Read the running process signature. Do not echo a caller-supplied pin.
private func runningDigest() -> String? {
    let flags = SecCSFlags(rawValue: 0)
    var me: SecCode?
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf(flags, &me) == errSecSuccess, let me = me,
          SecCodeCheckValidity(me, flags, nil) == errSecSuccess,
          SecCodeCopyStaticCode(me, flags, &code) == errSecSuccess, let code = code,
          SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
          let fields = info as? [String: Any],
          fields[kSecCodeInfoIdentifier as String] as? String == "com.skyagent.presscontroller",
          let hash = fields[kSecCodeInfoUnique as String] as? Data, hash.count == 20 else { return nil }
    return hash.map { String(format: "%02x", $0) }.joined()
}

@main @MainActor enum Controller {
    static func main() {
        alarm(4)
        guard Bundle.main.bundleIdentifier == "com.skyagent.presscontroller",
              CommandLine.arguments.count >= 2 else { exit(2) }
        let mode = CommandLine.arguments[1]
        if mode == "--preflight" {
            guard CommandLine.arguments.count == 3,
                  let id = UUID(uuidString: CommandLine.arguments[2]), id.uuidString == CommandLine.arguments[2],
                  let digest = runningDigest(), let request = ClickTargetPreflight(ticket: id, digest: digest)
            else { exit(2) }
            let app = NSApplication.shared
            _ = app.setActivationPolicy(.prohibited)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                let ax = AXIsProcessTrusted(), post = CGPreflightPostEventAccess()
                print(request.line(ax: ax, post: post), terminator: "")
                fflush(stdout)
                exit(0) // Report transport succeeded. Both grants must still be true.
            }
            app.run()
            exit(2)
        }
        guard CommandLine.arguments.count == 2 else { exit(2) }
        _ = NSApplication.shared
        let mock = mode == "--simulate"
        let pid = getppid()
        guard (mock || (ClickTargetPolicy.nativeEnabled && mode == "--once" && permitted())), isatty(STDIN_FILENO) == 0,
              pinned(pid), NSScreen.screens.count == 1, let display = NSScreen.screens.first,
              display.frame.origin == .zero, display.backingScaleFactor == 2 else { exit(4) }
        let height = display.frame.height
        func readState(_ phase: String) -> (PIDCheck.State, Int64, UUID)? {
            guard let line = readLine(), line.utf8.count <= 256 else { return nil }
            let f = line.split(separator: " ")
            guard f.count == 10, f[9] == phase, let approval = UUID(uuidString: String(f[8])),
                  approval.uuidString == f[8], let tag = UUID(uuidString: String(f[0])), let window = Int(f[1]),
                  let stamp = Double(f[2]), let x = Double(f[3]), let y = Double(f[4]),
                  let ox = Double(f[5]), let oy = Double(f[6]), let token = Int64(f[7]), token > 0,
                  [stamp,x,y,ox,oy].allSatisfy({ $0.isFinite }) else { return nil }
            let point = CGPoint(x: x, y: y)
            let state = PIDCheck.State(pid: pid, window: window, generation: tag,
                frame: Date(timeIntervalSince1970: stamp), rect: CGRect(x: ox,y: oy,width: 640,height: 360),
                point: point, foreground: NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                ownsPoint: NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window,
                active: pid == getppid(), controllerTrusted: mock || permitted(), targetVerified: pinned(pid))
            return (state, token, approval)
        }
        guard let (first, token, approval) = readState("PREPARE") else { exit(5) }
        guard first.foreground else { exit(10) }
        guard first.ownsPoint else { exit(11) }
        guard first.valid(at: Date()) else { exit(12) }
        let proof = first.generation.uuidString + " " + approval.uuidString
        print(proof, "ARMED")
        fflush(stdout)
        guard let (second, token2, consent) = readState("COMMIT"), token == token2, consent == approval else { exit(6) }
        var ticket = PIDCheck(first)
        guard let events = ticket.consume(first: first, second: second, now: Date(), primaryHeight: height)
        else { exit(7) }
        for event in [events.down, events.up] {
            event.setIntegerValueField(.eventSourceUserData, value: token)
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        guard pinned(pid), mock || permitted(), NSScreen.screens.count == 1,
              NSScreen.screens.first?.frame.height == height,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              NSWindow.windowNumber(at: first.point, belowWindowWithWindowNumber: 0) == first.window,
              first.valid(at: Date()) else { exit(8) }
        if mock {
            var seen: [CGEventType] = []
            for event in [events.down, events.up] { seen.append(event.type) }
            guard seen == [.leftMouseDown, .leftMouseUp],
                  ticket.consume(first: first, second: second, now: Date(), primaryHeight: height) == nil
            else { exit(9) }
            print(proof, "SIMULATED")
        } else {
            // No global fallback. Release only to the pinned child-owned target process.
            guard ClickTargetPolicy.nativeEnabled, permitted(), pinned(pid), !Task.isCancelled,
                  getppid() == pid, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  NSWindow.windowNumber(at: first.point, belowWindowWithWindowNumber: 0) == first.window,
                  NSScreen.screens.count == 1, NSScreen.screens.first?.frame == display.frame,
                  NSScreen.screens.first?.backingScaleFactor == 2, first.valid(at: Date()) else { exit(8) }
            events.down.postToPid(pid)
            events.up.postToPid(pid)
            print(proof, "SUBMITTED")
        }
    }
}
