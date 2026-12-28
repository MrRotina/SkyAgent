import ApplicationServices
import Foundation

public enum AccessibilityReadError: Error, Equatable {
    case invalidPID, notTrusted, unavailable
}

/// Lazy child lookup permits a bounded traversal even for large or cyclic trees.
public struct AXRoleNode {
    fileprivate let pid: Int32
    fileprivate let role: String
    fileprivate let children: (Int) -> [AXRoleNode]

    public init(pid: Int32, role: String, children: @escaping (Int) -> [AXRoleNode] = { _ in [] }) {
        self.pid = pid
        self.role = role
        self.children = children
    }
}

/// Synchronous AX IPC. Call off the main thread, only for an explicitly selected process.
public struct AccessibilityReader {
    private let isTrusted: () -> Bool
    private let root: (Int32) -> AXRoleNode?

    public init() {
        self.init(isTrusted: { AXIsProcessTrusted() }, root: { pid in
            Self.node(AXUIElementCreateApplication(pid), pid: pid)
        })
    }

    public init(isTrusted: @escaping () -> Bool, root: @escaping (Int32) -> AXRoleNode?) {
        self.isTrusted = isTrusted
        self.root = root
    }

    // Never expose an arbitrary, app-supplied role string.
    private static let allowed: Set<String> = [
        "AXApplication", "AXWindow", "AXGroup", "AXButton", "AXRadioButton", "AXCheckBox",
        "AXTextField", "AXTextArea", "AXStaticText", "AXLink", "AXImage", "AXTable",
        "AXRow", "AXColumn", "AXCell", "AXScrollArea", "AXList", "AXOutline", "AXTabGroup",
        "AXToolbar", "AXMenuBar", "AXMenu", "AXMenuItem", "AXSlider", "AXPopUpButton",
        "AXComboBox", "AXSheet", "AXDialog", "AXWebArea", "AXSplitGroup", "AXScrollBar"
    ]

    public func read(pid: Int32) throws -> [String] {
        guard pid > 0 else { throw AccessibilityReadError.invalidPID }
        guard isTrusted() else { throw AccessibilityReadError.notTrusted }
        guard let first = root(pid), first.pid == pid else { throw AccessibilityReadError.unavailable }
        var queue = [(first, 0)]
        var roles: [String] = []
        while roles.count < queue.count {
            let (node, depth) = queue[roles.count]
            roles.append(Self.allowed.contains(node.role) ? node.role : "AXUnknown")
            let remaining = 64 - queue.count
            guard depth < 4, remaining > 0 else { continue }
            for child in node.children(remaining).prefix(remaining) where child.pid == pid {
                queue.append((child, depth + 1))
            }
        }
        return roles
    }

    private static func node(_ element: AXUIElement, pid: Int32) -> AXRoleNode? {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success,
              let role = value as? String else { return nil }
        return AXRoleNode(pid: pid, role: role) { limit in
            var array: CFArray?
            guard AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString,
                                                  0, limit, &array) == .success,
                  let children = array as? [AXUIElement] else { return [] }
            return children.prefix(limit).compactMap { Self.node($0, pid: pid) }
        }
    }
}
