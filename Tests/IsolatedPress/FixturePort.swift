import AppKit
import ApplicationServices

/// Require a direct child and a kernel start timestamp even for Process launches
/// where Launch Services does not publish a launch date.
func childStart(_ pid: pid_t) -> Date? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size == MemoryLayout<kinfo_proc>.stride,
          info.kp_eproc.e_ppid == getpid(), info.kp_proc.p_pid == pid else { return nil }
    let start = info.kp_proc.p_un.__p_starttime
    guard start.tv_sec > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)

}

@MainActor final class FixturePort: PressPort {
    private let app: NSRunningApplication
    private let expected: Destination
    private let number: Int
    private let center: CGPoint
    private var used = false
    var trusted: Bool { AXIsProcessTrusted() }

    init(child: NSRunningApplication, window: UUID, number: Int, center: CGPoint) throws {
        guard let launched = childStart(child.processIdentifier), child.bundleIdentifier == "com.skyagent.pressfixture",
              child.processIdentifier > 0, child.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let plugins = Bundle.main.builtInPlugInsURL,
              child.bundleURL?.resolvingSymlinksInPath() == plugins.appendingPathComponent("PressFixture.app", isDirectory: true).resolvingSymlinksInPath(),
              number > 0, center.x.isFinite, center.y.isFinite else { throw Refusal.target }
        app = child
        expected = Destination(pid: child.processIdentifier, launch: launched, window: window,
                               bundle: "com.skyagent.pressfixture")
        self.number = number
        self.center = center
    }

    private func get(_ element: AXUIElement, _ name: String) throws -> CFTypeRef {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let result = value else { throw Refusal.target }
        return result
    }

    private func element(_ parent: AXUIElement, _ name: String) throws -> AXUIElement {
        let value = try get(parent, name)
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { throw Refusal.target }
        let item = value as! AXUIElement
        var pid: pid_t = 0
        guard AXUIElementGetPid(item, &pid) == .success, pid == expected.pid,
              AXUIElementSetMessagingTimeout(item, 0.1) == .success else { throw Refusal.target }
        return item
    }

    private func valid() -> Bool {
        trusted && !app.isTerminated && app.isActive && childStart(expected.pid) == expected.launch &&
        app.processIdentifier == expected.pid && app.bundleIdentifier == expected.bundle &&
        NSWorkspace.shared.frontmostApplication == app &&
        NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: 0) == number
    }

    private func resolve() throws -> (AXUIElement, Int) {
        guard valid() else { throw Refusal.target }
        let root = AXUIElementCreateApplication(expected.pid)
        guard AXUIElementSetMessagingTimeout(root, 0.1) == .success else { throw Refusal.denied }
        let w = try element(root, kAXFocusedWindowAttribute)
        let button = try element(root, kAXFocusedUIElementAttribute)
        guard try get(w, kAXIdentifierAttribute) as? String == expected.window.uuidString,
              try CFEqual(element(button, kAXWindowAttribute), w),
              try get(button, kAXRoleAttribute) as? String == kAXButtonRole,
              try get(button, kAXIdentifierAttribute) as? String == "mark-" + expected.window.uuidString,
              let label = try get(button, kAXTitleAttribute) as? String,
              ["Mark 0", "Mark 1"].contains(label), valid() else { throw Refusal.target }
        return (button, label == "Mark 0" ? 0 : 1)
    }

    func read() throws -> Reading {
        let (_, count) = try resolve()
        return Reading(destination: expected, focused: true, unobscured: true, count: count)
    }

    func pressOnce(allowed: () -> Bool) throws {
        guard !used else { throw Refusal.stopped }
        used = true
        let (button, count) = try resolve()
        guard count == 0, try get(button, kAXEnabledAttribute) as? Bool == true,
              valid(), allowed() else { throw Refusal.target }
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        else { throw Refusal.unexpected }
    }
}
