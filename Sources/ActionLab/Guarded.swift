import Foundation
import Combine

/// Coordinates use the board's top-left origin and AppKit screen points.
enum BoardScope { case probe, desktop }
struct BindingID: Equatable {
    var scope: BoardScope = .probe
    var bundle: String
    var pid: Int32
    var window: Int
    var instance: UUID
}

struct Surface: Equatable {
    var identity: BindingID
    var frame: CGRect
    var focused: Bool
    var trusted: Bool
    var geometryID = UUID()

    func point(_ action: Action, pinned: BindingID) throws -> CGPoint? {
        guard trusted else { throw Block.permission }
        if pinned.scope == .desktop {
            guard pinned.bundle == "com.skyagent.local", pinned.pid == ProcessInfo.processInfo.processIdentifier,
                  action == .point(x: 160, y: 80) else { throw Block.forbidden }
        } else if pinned.bundle != "com.skyagent.actionprobe" { throw Block.target }
        guard identity == pinned, focused,
              pinned.pid > 0, pinned.window > 0, frame.size == CGSize(width: 320, height: 160),
              frame.minX.isFinite, frame.maxX.isFinite, frame.minY.isFinite, frame.maxY.isFinite
        else { throw Block.target }
        switch action {
        case let .point(x, y):
            guard (0..<320).contains(x), (0..<160).contains(y) else { throw Block.bounds }
            let point = CGPoint(x: frame.minX + CGFloat(x) + 0.5, y: frame.maxY - CGFloat(y) - 0.5)
            guard frame.contains(point) else { throw Block.bounds }
            return point
        case let .hold(_, ms):
            guard (20...1500).contains(ms) else { throw Block.duration }
            return nil
        case .scroll, .typeText, .chord, .clearBoard: throw Block.forbidden
        }
    }
}

@MainActor protocol BoardPort: AnyObject {
    var state: Board { get }
    var requiresAllowance: Bool { get }
    func snapshot() throws -> Surface
    func owns(_ point: CGPoint) -> Bool
    func begin(_ action: Action, at point: CGPoint?, expected: Surface) throws
    func commit(_ action: Action, at point: CGPoint?, expected: Surface) throws
    func release(_ key: Action.Key)
}

/// One grant per immutable plan. No event queue, global dispatch or text input.
@MainActor final class GuardedExecutor: ActionExecutor, ObservableObject {
    enum State: String { case idle, armed, active, blocked }
    @Published private(set) var state: State = .idle
    let target: Target
    private let pinned: BindingID
    private let port: BoardPort
    private var grant: (Plan, Surface)?
    private var checked = false
    private var held: Action.Key?
    var board: Board { port.state }

    init(pinned: BindingID, port: BoardPort) {
        self.port = port
        self.pinned = pinned
        target = Target(application: "SkyAgentActionLab", window: pinned.instance, width: 320, height: 160)
    }

    private func check(_ action: Action, _ surface: Surface) throws -> CGPoint? {
        let live = try port.snapshot()
        guard live == surface else { throw Block.target }
        let point = try surface.point(action, pinned: pinned)
        if pinned.scope == .probe, case let .point(x, y) = action {
            // The approved action uses the fixed logical image, never raw screen coordinates.
            let grid = CGSize(width: target.width, height: target.height)
            let expected = ProbeMapping(surface: surface, pixels: grid, revision: surface.geometryID)
            let current = ProbeMapping(surface: live, pixels: grid, revision: live.geometryID)
            guard let mapped = expected.map(x: x, y: y, current: current),
                  mapped == point else { throw Block.target }
        }
        if let point = point, !port.owns(point) { throw Block.obscured }
        return point
    }

    func arm(_ plan: Plan) throws {
        guard state == .idle, held == nil, board.held == nil else { throw Block.busy }
        let surface = try port.snapshot()
        try ActionValidator(allowed: target).check(plan, current: Observation(target: target,
            revision: board.revision, time: ProcessInfo.processInfo.systemUptime),
            now: ProcessInfo.processInfo.systemUptime, lastStart: nil, consent: nil)
        _ = try check(plan.action, surface)
        grant = (plan, surface)
        state = .armed
    }

    func authorize(_ plan: Plan) throws {
        guard state == .armed, grant?.0 == plan, !checked else { throw Block.confirmation }
        checked = true
    }

    func start(_ action: Action) throws {
        guard checked, state == .armed, let (plan, surface) = grant, plan.action == action else {
            throw Block.confirmation
        }
        checked = false
        guard (0...10).contains(ProcessInfo.processInfo.systemUptime - plan.observation.time) else {
            throw Block.stale
        }
        let point = try check(action, surface)
        state = .active
        if case let .hold(key, _) = action { held = key }
        try port.begin(action, at: point, expected: surface)
    }

    func heartbeat() throws {
        guard state == .active, let (plan, surface) = grant else { throw Block.stopped }
        _ = try check(plan.action, surface)
    }

    func finish(_ action: Action) throws {
        guard state == .active, let (plan, surface) = grant, plan.action == action else { throw Block.stopped }
        let point = try check(action, surface)
        grant = nil
        try port.commit(action, at: point, expected: surface)
    }

    func releaseAll() {
        grant = nil
        checked = false
        if let key = held {
            port.release(key)
            if board.held == nil { held = nil }
        }
        state = held == nil ? .idle : .blocked
    }
}

/// Single-use controller for the separate native fixture. Never accepts text.
@MainActor final class ProbeSession {
    let gate: GuardedExecutor
    let lab: Lab
    private(set) var ticket: UUID?

    init(identity: BindingID, port: BoardPort) {
        let executor = GuardedExecutor(pinned: identity, port: port)
        gate = executor
        lab = Lab(executor: executor)
    }

    func arm(hold: Bool) throws {
        guard ticket == nil, !lab.running, !lab.stopped else { throw Block.busy }
        lab.propose(hold ? .hold(.space, milliseconds: 1200) : .point(x: 160, y: 80))
        guard let plan = lab.plan else { throw Block.stopped }
        do {
            try gate.arm(plan)
            ticket = plan.id
        } catch {
            stop()
            throw error
        }
    }

    func confirm(_ id: UUID) {
        guard ticket == id, lab.plan?.id == id, gate.state == .armed else {
            stop()
            return
        }
        ticket = nil
        lab.execute()
    }

    func stop() {
        ticket = nil
        lab.cancel(emergency: true)
    }
}

/// One ticket per opening. The native allowance belongs to the host, not the window.
@MainActor final class DesktopAllowance {
    private(set) var available = true
    func reserve() throws {
        guard available else { throw Block.forbidden }
        available = false
    }
}

@MainActor final class DesktopTrial {
    private(set) var session: ProbeSession?
    private(set) var ended = false
    private let allowance: DesktopAllowance
    private let now: () -> TimeInterval
    private let deadline: TimeInterval
    init(allowance: DesktopAllowance, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.allowance = allowance
        now = clock
        deadline = clock() + 30
    }
    var canPrepare: Bool { session == nil && !ended && now() + 10 <= deadline }
    func prepare(_ port: BoardPort, native: Bool) throws {
        guard canPrepare else { throw Block.stopped }
        guard port.requiresAllowance == native else { throw Block.forbidden }
        let surface = try port.snapshot()
        guard surface.identity.scope == .desktop else { throw Block.target }
        let candidate = ProbeSession(identity: surface.identity, port: port)
        try candidate.arm(hold: false)
        if native { try allowance.reserve() }
        session = candidate
    }
    func confirm() {
        guard !ended, now() < deadline, let s = session, let id = s.ticket else { stop(); return }
        s.confirm(id)
    }
    func poll(focused: Bool) {
        guard !ended else { return }
        if !focused || now() >= deadline ||
            (session?.lab.plan.map { ProcessInfo.processInfo.systemUptime - $0.observation.time >= 10 } ?? false) {
            stop()
        }
    }
    func stop() { ended = true; session?.stop() }
}

/// One visual sample of the probe content, excluding borders and letterboxing.
/// The source must rotate revision on every geometry or focus transition.
public struct ProbeMapping {
    let surface: Surface
    let pixels: CGSize
    let revision: UUID

    // Top-left integer pixel index to bottom-left AppKit screen points.
    // This conversion grants no authority to dispatch an input event.
    func map(x: Int, y: Int, current: ProbeMapping) -> CGPoint? {
        let id = surface.identity
        guard id.scope == .probe, id.bundle == "com.skyagent.actionprobe",
              id.pid > 0, id.window > 0, surface.trusted, surface.focused,
              current.revision == revision, current.surface == surface, current.pixels == pixels else { return nil }
        return Self.pixelCenter(x: x, y: y, pixels: pixels, rect: surface.frame)
    }

    public static func pixelCenter(x: Int, y: Int, pixels: CGSize, rect: CGRect) -> CGPoint? {
        guard rect.size.width > 0, rect.size.height > 0,
              [rect.minX, rect.maxX, rect.minY, rect.maxY].allSatisfy({ $0.isFinite }),
              [pixels.width, pixels.height].allSatisfy({ (1...16384).contains($0) && $0.rounded() == $0 }),
              x >= 0, y >= 0, CGFloat(x) < pixels.width, CGFloat(y) < pixels.height else { return nil }
        let point = CGPoint(x: rect.minX + (CGFloat(x) + 0.5) * rect.width / pixels.width,
                            y: rect.maxY - (CGFloat(y) + 0.5) * rect.height / pixels.height)
        guard point.x > rect.minX, point.x < rect.maxX,
              point.y > rect.minY, point.y < rect.maxY else { return nil }
        return point
    }
}
