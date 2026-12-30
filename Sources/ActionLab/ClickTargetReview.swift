import AppKit
import Combine

/// Benchmark-only attachment. The application never searches for a target by
/// title or launches a controller. Only the owner of the existing child may bind.
@MainActor public final class ClickTargetReview: ObservableObject {
    /// Parse the controller's own preflight, bound to the paired binary.
    /// An expired, incomplete or negative result cannot select a backend.
    public struct PermissionReceipt {
        fileprivate let hash: String
        fileprivate let checked: TimeInterval
        public init?(controllerHash: String, exitStatus: Int32, output: Data, checkedUptime: TimeInterval) {
            guard exitStatus == 0, output == Data("AX true post true\n".utf8),
                  controllerHash.utf8.count == 40, checkedUptime.isFinite, checkedUptime > 0,
                  (0...15).contains(ProcessInfo.processInfo.systemUptime - checkedUptime) else { return nil }
            hash = controllerHash
            checked = checkedUptime
        }
    }

    public struct Attachment {
        public let source: String
        public let native: Bool
        fileprivate let child: Process
        fileprivate let generation: UUID
        fileprivate let window: Int
        public let bounds: CGRect
        fileprivate let fixtureHash: String
        fileprivate let controllerHash: String
        fileprivate let permission: @MainActor () -> Bool

        @MainActor public func available() -> Bool {
            let root = Bundle.main.bundleURL
            let expected = root.appendingPathComponent("Contents/MacOS/ClickTarget")
            return root.lastPathComponent == "SkyAgent.app" &&
                root.deletingLastPathComponent().lastPathComponent == "Benchmark" &&
                Bundle.main.bundleIdentifier == "com.skyagent.local" &&
                child.executableURL?.standardizedFileURL == expected && expected.resolvingSymlinksInPath() == expected &&
                (!native || ClickTargetPolicy.nativeEnabled) && child.arguments == [native ? "--pid-once" : "--pid-simulate"] && child.isRunning && permission() &&
                ClickTargetChannel.validatePair(pid: child.processIdentifier, fixtureHash: fixtureHash, controllerHash: controllerHash)
        }

        /// The owner transfers only the two private pipes. EOF ends the fixture.
        @MainActor public func disconnect() {
            try? (child.standardInput as? Pipe)?.fileHandleForWriting.close()
            try? (child.standardOutput as? Pipe)?.fileHandleForReading.close()
        }

        /// The caller owns the private pipes, build pins, READY record and
        /// independent controller preflight. Never substitute host AX trust.
        @MainActor public init?(child: Process, ready: [String], fixtureHash: String, controllerHash: String, native: Bool = false,
                     preflight: @escaping @MainActor () -> PermissionReceipt?) {
            let allowed: @MainActor () -> Bool = {
                guard let receipt = preflight(), receipt.hash == controllerHash else { return false }
                return (0...15).contains(ProcessInfo.processInfo.systemUptime - receipt.checked)
            }
            guard child.isRunning, (!native || ClickTargetPolicy.nativeEnabled) && child.arguments == [native ? "--pid-once" : "--pid-simulate"],
                  child.processIdentifier > 1, ready.count == 4, let generation = UUID(uuidString: ready[0]),
                  generation.uuidString == ready[0], let window = Int(ready[1]), window > 0,
                  UInt32(exactly: window) != nil, let x = Int(ready[2]), let y = Int(ready[3]),
                  (0...100000).contains(x), (0...100000).contains(y), allowed() else { return nil }
            self.native = native
            self.source = "window:\(child.processIdentifier):\(window)"
            self.child = child
            self.generation = generation
            self.window = window
            self.bounds = CGRect(x: x, y: y, width: 640, height: 360)
            self.fixtureHash = fixtureHash
            self.controllerHash = controllerHash
            self.permission = allowed
        }
    }

    public enum Phase: Equatable { case idle, watching, review, pending, simulated, verified, uncertain, blocked, stopped }
    @Published public private(set) var phase = Phase.idle
    public private(set) var handoff = "未建立投递通道"
    public private(set) var refusal = "未通过专用目标校验"
    @Published public private(set) var approval: UUID?
    @Published public private(set) var localPoint: CGPoint?
    private var attachment: Attachment?
    private var channel: ClickTargetChannel?
    private var session: ClickTargetSession?
    private var job: Task<Void, Never>?
    private var lastMarker: CGPoint?
    private var lastStamp = Date.distantPast
    private var current: (@MainActor () -> Bool)?
    private var limit = 0.0

    public private(set) var native = false
    @Published public private(set) var visualCount: Int?
    public init() {}

    public func attach(_ input: Attachment, current: @escaping @MainActor () -> Bool) {
        guard phase == .idle, current(), input.available() else { return }
        native = input.native
        attachment = input
        self.current = current
        limit = ProcessInfo.processInfo.systemUptime + 4
        phase = .watching
    }

    public func tick() {
        guard phase == .watching || phase == .review || phase == .pending else { return }
        guard let input = attachment, input.child.isRunning else { reject("专用目标已退出"); return }
        guard current?() == true else { reject("采集会话已变更或帧转换失败"); return }
        guard input.permission() else { reject("控制器独立许可已失效"); return }
        guard ProcessInfo.processInfo.systemUptime < limit else { reject("本次审核时限已到"); return }
        if let channel = channel, channel.awaitingVision, visualCount != channel.proofCount {
            visualCount = channel.proofCount
        }
        if let channel = channel, !channel.live() {
            reject(channel.expired ? "审核帧已过期" : "目标失焦、被遮挡或连接中断")
        }
    }

    /// The first stable pair creates a single approval. Later frames may
    /// invalidate that approval but never silently move or extend it.
    public func observe(source: String, image: CGImage, capturedAt: Date) {
        tick()
        guard phase == .watching || phase == .review || phase == .pending else { return }
        guard let info = attachment, info.source == source, capturedAt > lastStamp else { reject("来源变更或帧时间未递增"); return }
        if phase == .pending, let channel = channel, channel.committed && channel.native {
            lastStamp = capturedAt
            channel.observe(source: source, image: image, capturedAt: capturedAt)
            return
        }
        guard
              (0...1).contains(Date().timeIntervalSince(capturedAt)),
              let hit = try? ClickTargetProof.centroid(image, rect: info.bounds, blue: false)
        else { reject("未取得新鲜且唯一的红色标记"); return }
        lastStamp = capturedAt
        guard let prior = lastMarker else { lastMarker = hit; return }
        guard abs(prior.x - hit.x) <= 1, abs(prior.y - hit.y) <= 1 else { reject("标记移位"); return }
        guard phase == .watching, let current = current else { return }
        let pid = info.child.processIdentifier
        let pair = ClickTargetChannel.validatePair(pid: pid, fixtureHash: info.fixtureHash, controllerHash: info.controllerHash)
        let target = ClickTargetSession.Snapshot(pid: info.child.processIdentifier, window: info.window,
            generation: info.generation, capturedAt: capturedAt, rect: info.bounds, marker: hit,
            controllerBundle: "com.skyagent.presscontroller", verifiedTarget: "ClickTarget",
            pinnedPair: pair, parentAlive: info.child.isRunning, active: NSRunningApplication(processIdentifier: pid)?.isActive == true,
            foreground: NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
            ownsPoint: ClickTargetChannel.owns(pid, info.window, info.bounds, hit),
            axAllowed: info.permission(), postAllowed: info.permission(),
            singleRetinaDisplay: NSScreen.screens.count == 1 && NSScreen.screens.first?.backingScaleFactor == 2)
        // Snapshot eligibility alone is insufficient. The channel verifies signatures,
        // exact binary, foreground, window ownership and display before staging.
        guard let channel = ClickTargetChannel(child: info.child, native: info.native, target: target,
                fixtureHash: info.fixtureHash, controllerHash: info.controllerHash,
                current: { current() && info.permission() }), channel.live() else { finish(.blocked); return }
        self.channel = channel
        let review = ClickTargetSession(route: info.native ? .system : .memory, backend: channel) { [weak channel] in
            channel?.live() == true ? target : nil
        }
        session = review
        review.stage([target.step], observed: target)
        guard let pending = review.preview else { finish(.blocked); return }
        approval = pending.approval
        localPoint = CGPoint(x: hit.x - info.bounds.minX, y: info.bounds.maxY - hit.y)
        phase = .review
    }

    public func confirm(_ id: UUID) {
        tick()
        guard phase == .review, approval == id, let session = session,
              let pending = session.preview, id == pending.approval else { return }
        approval = nil
        phase = .pending
        job = Task { @MainActor [weak self] in
            await session.confirm(pending)
            guard let self = self, self.session === session, self.phase == .pending else { return }
            guard session.feedback?.request == pending else { self.reject("未收到匹配的控制器回执或后续视觉证据"); return }
            switch session.state {
            case .verifiedNative: self.visualCount = 2; self.finish(.verified)
            case .simulated: self.finish(.simulated)
            default: self.finish(.blocked)
            }
        }
    }

    public func stop() {
        guard phase == .watching || phase == .review || phase == .pending else { return }
        finish(.stopped)
    }

    private func reject(_ cause: String) {
        refusal = cause
        finish(.blocked)
    }

    private func finish(_ terminal: Phase) {
        let unresolved = channel?.native == true && channel?.committed == true && terminal != .verified
        if let channel = channel {
            handoff = (channel.native ? "专用单击" : "零投递模拟") + " · " + channel.milestone.rawValue
        }
        phase = unresolved ? .uncertain : terminal
        job?.cancel()
        job = nil
        session?.stop()
        channel?.cancel()
        if channel == nil { attachment?.disconnect() }
        session = nil
        channel = nil
        approval = nil
        localPoint = nil
        attachment = nil
        current = nil
        lastMarker = nil
    }
}
