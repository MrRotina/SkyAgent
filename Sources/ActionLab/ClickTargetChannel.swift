import AppKit
import Security

/// Accept only an existing child of the benchmark host and the exact pair
/// pinned by the release operator. No launcher, discovery or permission request.
@MainActor final class ClickTargetChannel: ClickTargetBackend {
    typealias Snapshot = ClickTargetSession.Snapshot
    typealias Request = ClickTargetSession.Request
    typealias Feedback = ClickTargetSession.Feedback

    let native: Bool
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

    init?(child: Process, native: Bool, target: Snapshot, fixtureHash: String, controllerHash: String,
          current: @escaping @MainActor () -> Bool) {
        let bundle = Bundle.main.bundleURL
        let fixture = bundle.appendingPathComponent("Contents/MacOS/ClickTarget")
        let controller = bundle.deletingLastPathComponent().appendingPathComponent("SkyAgentPressController.app")
        guard Bundle.main.bundleIdentifier == "com.skyagent.local", bundle.lastPathComponent == "SkyAgent.app",
              bundle.deletingLastPathComponent().lastPathComponent == "Benchmark",
              child.isRunning, child.processIdentifier == target.pid,
              (!native || ClickTargetPolicy.nativeEnabled), child.arguments == [native ? "--pid-once" : "--pid-simulate"], child.executableURL?.standardizedFileURL == fixture,
              fixture.resolvingSymlinksInPath() == fixture, controller.resolvingSymlinksInPath() == controller,
              let fixturePin = Self.requirement("ClickTarget", fixtureHash),
              let controllerPin = Self.requirement("com.skyagent.presscontroller", controllerHash),
              let toChild = child.standardInput as? Pipe, let fromChild = child.standardOutput as? Pipe,
              target.eligible(at: Date()) else { return nil }
        self.native = native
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

    var expired: Bool {
        !(native && committed) && !(0...1).contains(Date().timeIntervalSince(identity.capturedAt))
    }

    func live() -> Bool {
        guard !closed, !Task.isCancelled, child.isRunning, child.processIdentifier == identity.pid,
              (native && committed || identity.eligible(at: Date())), current(), NSScreen.screens.count == 1,
              let screen = NSScreen.screens.first, screen.frame.origin == .zero, screen.backingScaleFactor == 2,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == identity.pid,
              Self.owns(identity.pid, identity.window, identity.rect, identity.marker)
        else { return false }
        return !closed
    }

    // Last completed protocol milestone survives teardown. Never retain raw replies.
    enum Milestone: String {
        case bound = "已绑定目标，未提交"
        case preparing = "已请求准备，未提交"
        case armed = "准备已确认，未提交"
        case commitAttempt = "已尝试提交，未核实回执"
        case acknowledged = "回执已匹配，等待视觉证据"
        case firstFrame = "回执已匹配，视觉证据 1/2"
        case bothFrames = "回执已匹配，视觉证据 2/2"
        case simulated = "模拟通道已确认，零系统投递"
    }
    private(set) var milestone = Milestone.bound
    private(set) var committed = false
    private var proof: ClickTargetProofGate?
    var awaitingVision: Bool { proof?.state == .visual }
    var proofCount: Int { proof?.confirmedFrames ?? 0 }
    var verifiedNative: Bool { native && committed && proof?.state == .verified }

    func observe(source: String, image: CGImage, capturedAt: Date) {
        guard live(), awaitingVision else { return }
        proof?.observe(image, source: source, generation: identity.generation,
                       sequence: capturedAt.timeIntervalSinceReferenceDate.bitPattern,
                       captured: capturedAt, now: Date(), rect: identity.rect)
        if verifiedNative { milestone = .bothFrames }
        else if awaitingVision && proofCount == 1 { milestone = .firstFrame }
    }

    private func line(until deadline: TimeInterval) async throws -> Data {
        var bytes = Data()
        while !closed, !Task.isCancelled, bytes.count < 110, ProcessInfo.processInfo.systemUptime < deadline {
            var byte: UInt8 = 0
            let n = read(input.fileDescriptor, &byte, 1)
            if n < 0 && (errno == EAGAIN || errno == EINTR) {
                try await Task.sleep(nanoseconds: 4_000_000)
                continue
            }
            guard n == 1 else { throw ClickTargetHost.Failure.target }
            bytes.append(byte)
            if byte == 10 { return bytes }
        }
        throw ClickTargetHost.Failure.timeout
    }

    func submit(_ request: Request, board: BoardTask) async -> Feedback? {
        guard !consumed else { return nil }
        consumed = true
        guard !native || ClickTargetPolicy.nativeEnabled,
              request.target == identity, request.board == board.boardID,
              request.action == identity.step, board.matches(request.action, approval: request.approval, revision: 0),
              live(), pinned(), live() else { cancel(); return nil }
        let tag = identity.generation.uuidString
        let token = request.approval.uuidString
        let p = identity.marker
        let mode = native ? "pid" : "simulate"
        let start = "\(tag) \(identity.window) \(identity.capturedAt.timeIntervalSince1970) \(p.x) \(p.y) \(mode) \(token)\n"
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        do {
            try output.write(contentsOf: Data(start.utf8))
            milestone = .preparing
            guard try await line(until: deadline) == Data("\(tag) \(token) ARMED\n".utf8),
                  live(), pinned(), live(),
                  board.matches(request.action, approval: request.approval, revision: 0),
                  !native || (ClickTargetPolicy.nativeEnabled && board.confirm(request.approval))
            else { cancel(); return nil }
            milestone = .armed
            // Only this second message permits the child to finish its independent
            // handshake. From this point, a lost ACK must never permit a retry.
            guard CGPreflightScreenCaptureAccess(), pinned(), live(), !closed, !Task.isCancelled,
                  !native || ClickTargetHost.consumeNativeAttempt(for: child)
            else { cancel(); return nil }
            proof = ClickTargetProofGate(mode: native ? .native : .simulate,
                generation: identity.generation, approval: request.approval,
                sourceID: "window:\(identity.pid):\(identity.window)", rect: identity.rect,
                point: p, submitted: Date(), sequence: identity.capturedAt.timeIntervalSinceReferenceDate.bitPattern)
            committed = true
            milestone = .commitAttempt
            try output.write(contentsOf: Data("\(tag) \(token) CONFIRM\n".utf8))
            let reply = try await line(until: deadline)
            guard live() else { cancel(); return nil }
            proof?.receive(reply, for: request.approval, at: Date())
            if !native {
                guard proof?.state == .simulated else { cancel(); return nil }
                milestone = .simulated
                return await memory.submit(request, board: board)
            }
            guard awaitingVision else { cancel(); return nil }
            milestone = .acknowledged
            let until = ProcessInfo.processInfo.systemUptime + 1.25
            while awaitingVision && live() && ProcessInfo.processInfo.systemUptime < until {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard verifiedNative, live(), pinned() else { cancel(); return nil }
            return Feedback(request: request, receipt: nil)
        } catch { cancel(); return nil }
    }

    func cancel() {
        guard !closed else { return }
        closed = true
        proof?.stop()
        memory.cancel()
        try? output.close()
        try? input.close()
    }
}
