import AppKit

// One-shot event construction for the synthetic fixture. No dispatch API, arbitrary PID argument or persistent grant.
struct PIDCheck {
    struct State: Equatable {
        var pid: pid_t
        var window: Int
        var generation: UUID
        var frame: Date
        var rect: CGRect
        var point: CGPoint
        var foreground: Bool
        var ownsPoint: Bool
        var active: Bool
        var controllerTrusted: Bool
        var targetVerified: Bool

        func valid(at now: Date) -> Bool {
            pid > 0 && window > 0 && foreground && ownsPoint && active &&
            controllerTrusted && targetVerified && (0...1).contains(now.timeIntervalSince(frame)) &&
            rect.size == CGSize(width: 640, height: 360) && rect.insetBy(dx: 12, dy: 12).contains(point)
        }
    }

    private let pinned: State
    private var consumed = false

    init(_ pinned: State) { self.pinned = pinned }

    mutating func rehearse(first: State, second: State, now: Date, primaryHeight: CGFloat) -> Bool {
        consume(first: first, second: second, now: now, primaryHeight: primaryHeight) != nil
    }

    mutating func consume(first: State, second: State, now: Date, primaryHeight: CGFloat)
        -> (down: CGEvent, up: CGEvent)? {
        guard !consumed else { return nil }
        consumed = true
        guard first == pinned, second == pinned, first.valid(at: now), second.valid(at: now),
              primaryHeight.isFinite, primaryHeight > 0 else { return nil }
        let quartz = CGPoint(x: pinned.point.x, y: primaryHeight - pinned.point.y)
        guard quartz.x.isFinite, quartz.y.isFinite,
              let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                 mouseCursorPosition: quartz, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                               mouseCursorPosition: quartz, mouseButton: .left),
              down.location == quartz, up.location == quartz else { return nil }
        return (down, up)
    }

    static func regression(_ snapshot: State, height: CGFloat) -> Bool {
        // Exercise permission and identity gates with injected values only.
        var baseline = snapshot
        baseline.controllerTrusted = true
        baseline.targetVerified = true
        let now = Date()
        for fault in 0..<12 {
            var altered = baseline
            switch fault {
            case 0: altered.pid = 0
            case 1: altered.window += 1
            case 2: altered.generation = UUID()
            case 3: altered.frame = now.addingTimeInterval(-2)
            case 4: altered.rect.origin.x += 10
            case 5: altered.point.x += 1
            case 6: altered.foreground = false
            case 7: altered.ownsPoint = false
            case 8: altered.active = false
            case 9: altered.controllerTrusted = false
            case 10: altered.targetVerified = false
            default: altered.frame = now.addingTimeInterval(1)
            }
            var a = PIDCheck(baseline), b = PIDCheck(baseline)
            guard !a.rehearse(first: altered, second: baseline, now: now, primaryHeight: height),
                  !b.rehearse(first: baseline, second: altered, now: now, primaryHeight: height),
                  !b.rehearse(first: baseline, second: baseline, now: now, primaryHeight: height) else { return false }
        }
        var expired = PIDCheck(baseline)
        guard !expired.rehearse(first: baseline, second: baseline,
                                now: now.addingTimeInterval(2), primaryHeight: height) else { return false }
        var pair = PIDCheck(baseline)
        return pair.rehearse(first: baseline, second: baseline, now: now, primaryHeight: height) &&
            !pair.rehearse(first: baseline, second: baseline, now: now, primaryHeight: height)
    }
}
