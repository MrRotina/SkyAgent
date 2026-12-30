import AppKit
import Security

/// Accept only an existing child of the benchmark host and the exact pair
/// pinned by the release operator. No launcher, discovery or permission request.
@MainActor final class ClickTargetChannel: ClickTargetBackend {
    typealias Snapshot = ClickTargetSession.Snapshot
    typealias Request = ClickTargetSession.Request
    typealias Feedback = ClickTargetSession.Feedback

    private let child: Process
    private let controller: URL
    private let fixturePin: SecRequirement
    private let controllerPin: SecRequirement
    private let output: FileHandle
    private let input: FileHandle
    private let identity: Snapshot
    private let current: @MainActor () -> Bool
    private let memory = MemoryClickTargetBackend()
    private var consumed = false
    private var closed = false

    private static func requirement(_ identifier: String, _ digest: String) -> SecRequirement? {
        guard digest.utf8.count == 40, digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        let rule = "identifier \"\(identifier)\" and cdhash H\"\(digest)\""
        var result: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, SecCSFlags(rawValue: 0), &result) == errSecSuccess
        else { return nil }
        return result
    }

    init?(child: Process, target: Snapshot, fixtureHash: String, controllerHash: String,
          current: @escaping @MainActor () -> Bool) {
        let bundle = Bundle.main.bundleURL
        let fixture = bundle.appendingPathComponent("Contents/MacOS/ClickTarget")
        let controller = bundle.deletingLastPathComponent().appendingPathComponent("SkyAgentPressController.app")
        guard Bundle.main.bundleIdentifier == "com.skyagent.local", bundle.lastPathComponent == "SkyAgent.app",
              bundle.deletingLastPathComponent().lastPathComponent == "Benchmark",
              child.isRunning, child.processIdentifier == target.pid,
              child.arguments == ["--pid-simulate"], child.executableURL?.standardizedFileURL == fixture,
              fixture.resolvingSymlinksInPath() == fixture, controller.resolvingSymlinksInPath() == controller,
              let fixturePin = Self.requirement("ClickTarget", fixtureHash),
              let controllerPin = Self.requirement("com.skyagent.presscontroller", controllerHash),
              let toChild = child.standardInput as? Pipe, let fromChild = child.standardOutput as? Pipe,
              target.eligible(at: Date()) else { return nil }
        self.child = child
        self.controller = controller
        self.fixturePin = fixturePin
        self.controllerPin = controllerPin
        self.output = toChild.fileHandleForWriting
        self.input = fromChild.fileHandleForReading
        self.identity = target
        self.current = current
        let flags = fcntl(input.fileDescriptor, F_GETFL)
        guard flags >= 0, flags & O_NONBLOCK != 0, pinned() else { return nil }
    }

    static func validatePair(pid: Int32, fixtureHash: String, controllerHash: String) -> Bool {
        let controller = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("SkyAgentPressController.app")
        guard let fixturePin = requirement("ClickTarget", fixtureHash),
              let controllerPin = requirement("com.skyagent.presscontroller", controllerHash) else { return false }
        return pinned(pid, controller, fixturePin, controllerPin)
    }

    private func pinned() -> Bool {
        Self.pinned(identity.pid, controller, fixturePin, controllerPin)
    }

    private static func pinned(_ pid: Int32, _ controller: URL, _ fixturePin: SecRequirement,
                               _ controllerPin: SecRequirement) -> Bool {
        let flags = SecCSFlags(rawValue: 0)
        var guest: SecCode?
        var code: SecStaticCode?
        let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
        return SecCodeCopyGuestWithAttributes(nil, attributes, flags, &guest) == errSecSuccess &&
            guest.map { SecCodeCheckValidity($0, flags, fixturePin) == errSecSuccess } == true &&
            SecStaticCodeCreateWithPath(controller as CFURL, flags, &code) == errSecSuccess &&
            code.map { SecStaticCodeCheckValidity($0, flags, controllerPin) == errSecSuccess } == true
    }

    static func owns(_ pid: Int32, _ window: Int, _ rect: CGRect, _ point: CGPoint) -> Bool {
        guard let number = UInt32(exactly: window), number > 0,
              NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window,
              let records = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String:Any]],
              records.count == 1, let info = records.first,
              info[kCGWindowOwnerPID as String] as? Int32 == pid,
              info[kCGWindowIsOnscreen as String] as? Bool == true,
              let raw = info[kCGWindowBounds as String] as? [String:Any],
              let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary),
              let screen = NSScreen.screens.first else { return false }
        return bounds == CGRect(x: rect.minX, y: screen.frame.height - rect.maxY, width: 640, height: 360)
    }

    func live() -> Bool {
        guard !closed, !Task.isCancelled, child.isRunning, child.processIdentifier == identity.pid,
              identity.eligible(at: Date()), current(), NSScreen.screens.count == 1,
              let screen = NSScreen.screens.first, screen.frame.origin == .zero, screen.backingScaleFactor == 2,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == identity.pid,
              Self.owns(identity.pid, identity.window, identity.rect, identity.marker)
        else { return false }
        return !closed
    }

    func submit(_ request: Request, board: BoardTask) async -> Feedback? {
        guard !consumed else { return nil }
        consumed = true
        guard request.target == identity, request.board == board.boardID,
              request.action == identity.step, board.matches(request.action, approval: request.approval, revision: 0),
              live(), pinned(), live() else { cancel(); return nil }
        let tag = identity.generation.uuidString
        let p = identity.marker
        // The only encodable wire command asks for zero-event simulation.
        let line = "\(tag) \(identity.window) \(identity.capturedAt.timeIntervalSince1970) \(p.x) \(p.y) simulate\n"
        var gate = ClickTargetProofGate(mode: .simulate, generation: identity.generation,
            approval: request.approval, sourceID: "window:\(identity.pid):\(identity.window)",
            rect: identity.rect, point: p, submitted: Date(), sequence: 1)
        do {
            try output.write(contentsOf: Data(line.utf8))
            var bytes = Data()
            let deadline = ProcessInfo.processInfo.systemUptime + 1
            while !closed, !Task.isCancelled, bytes.count < 100, ProcessInfo.processInfo.systemUptime < deadline {
                var byte: UInt8 = 0
                let n = read(input.fileDescriptor, &byte, 1)
                if n < 0 && (errno == EAGAIN || errno == EINTR) {
                    try await Task.sleep(nanoseconds: 5_000_000)
                    continue
                }
                guard n == 1 else { break }
                bytes.append(byte)
                if byte == 10 {
                    gate.receive(bytes, for: request.approval, at: Date())
                    guard gate.state == .simulated, live() else { break }
                    return await memory.submit(request, board: board)
                }
            }
        } catch { gate.stop() }
        cancel()
        return nil
    }

    func cancel() {
        guard !closed else { return }
        closed = true
        memory.cancel()
        try? output.close()
        try? input.close()
    }
}
