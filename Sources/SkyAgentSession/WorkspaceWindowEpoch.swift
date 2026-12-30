import Foundation

/// Sampled by the owner of the selected child, never on the capture queue.
/// A frame started before an observed geometry change cannot acquire the
/// new window identity when its asynchronous OCR result eventually arrives.
public struct WorkspaceWindowEpoch {
    private var window: WorkspaceReading.Window?
    private var since = Date.distantFuture
    private var generation = UUID()

    public init() {}

    public mutating func observe(_ current: WorkspaceReading.Window?, at now: Date) {
        guard current != window else { return }
        window = current
        since = now
        generation = UUID()
    }

    public func source(for capture: Date, now: Date) -> UUID? {
        guard window != nil, capture > since, capture <= now else { return nil }
        return generation
    }
}
