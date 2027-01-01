import Foundation

/// A target launched for this trial only. Never resolve a process by display name.
struct Destination: Equatable {
    let pid: Int32
    let launch: Date
    let window: UUID
    let bundle: String
}

struct Reading {
    let destination: Destination
    let focused: Bool
    let unobscured: Bool
    let count: Int
}

@MainActor protocol PressPort: AnyObject {
    var trusted: Bool { get }
    func read() throws -> Reading
    func pressOnce(allowed: () -> Bool) throws
}

@MainActor protocol StopKey: AnyObject {
    func install(_ stop: @escaping () -> Void) throws
    func remove()
}

enum Refusal: Error { case denied, target, expired, stopped, unexpected }

/// Isolated from the local event path. A semantic press never leaves a key down.
@MainActor final class PressTrial {
    enum Phase { case idle, armed, dispatched, verified, stopped, uncertain }
    private(set) var phase = Phase.idle
    private let expected: Destination
    private let port: PressPort
    private let key: StopKey
    private let now: () -> TimeInterval
    private var ticket: UUID?
    private var deadline: TimeInterval = 0
    private var timer: Timer?
    private var installed = false
    init(expected: Destination, port: PressPort, key: StopKey,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.expected = expected
        self.port = port
        self.key = key
        self.now = now
    }

    private func sample() throws -> Int {
        guard port.trusted else { throw Refusal.denied }
        guard expected.bundle == "com.skyagent.pressfixture", expected.pid > 0,
              expected.pid != ProcessInfo.processInfo.processIdentifier else { throw Refusal.target }
        let s = try port.read()
        guard s.destination == expected, s.focused, s.unobscured else { throw Refusal.target }
        guard now() < deadline else { throw Refusal.expired }
        return s.count
    }

    func arm(approved: Bool) throws -> UUID {
        guard phase == .idle, approved, port.trusted else { throw Refusal.denied }
        deadline = now() + 5
        do {
            try key.install { [weak self] in self?.stop() }
            installed = true
            guard try sample() == 0, phase == .idle else { throw Refusal.unexpected }
            let id = UUID()
            ticket = id
            phase = .armed
            timer = Timer.scheduledTimer(timeInterval: 0.05, target: self,
                                         selector: #selector(poll), userInfo: nil, repeats: true)
            return id
        } catch { stop(); throw error }
    }

    func confirm(_ id: UUID) throws {
        do {
            guard phase == .armed, ticket == id, try sample() == 0,
                  phase == .armed, port.trusted else { throw Refusal.stopped }
            ticket = nil
            phase = .dispatched
            try port.pressOnce { self.phase == .dispatched && self.now() < self.deadline && self.port.trusted }
            poll()
        } catch { stop(); throw error }
    }

    @objc func poll() {
        guard phase == .armed || phase == .dispatched else { return }
        do {
            let count = try sample()
            if count == 0 { return }
            guard phase == .dispatched, count == 1 else { throw Refusal.unexpected }
            phase = .verified
            cleanup()
        } catch { stop() }
    }

    func stop() {
        if phase == .dispatched { phase = .uncertain }
        else if phase != .verified && phase != .uncertain { phase = .stopped }
        cleanup()
    }
    private func cleanup() {
        ticket = nil
        timer?.invalidate()
        timer = nil
        if installed { installed = false; key.remove() }
    }
}
