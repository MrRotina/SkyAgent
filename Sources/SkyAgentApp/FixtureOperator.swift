#if SYNTHETIC_TEST
import AppKit
import SwiftUI
import SkyAgentActions

/// This panel must never make SkyAgent the key application. Losing the fixture
/// focus still invalidates the review in the host, fixture and controller.
@MainActor final class FixtureOperator: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init?(review: ClickTargetReview, target: CGRect) {
        guard NSScreen.screens.count == 1, let area = NSScreen.screens.first?.visibleFrame else { return nil }
        let rect = CGRect(x: floor(area.midX) - 270, y: target.maxY + 12, width: 540, height: 72)
        guard area.contains(rect), !rect.intersects(target) else { return nil }
        super.init(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = .floating
        isMovable = false
        isExcludedFromWindowsMenu = true
        contentView = NSHostingView(rootView: FixtureStatus(review: review).padding(12))
        orderFrontRegardless()
    }
}
#endif
