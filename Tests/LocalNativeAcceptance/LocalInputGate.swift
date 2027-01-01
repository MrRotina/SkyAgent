import Foundation
import CoreGraphics

/// Dedicated acceptance target only. This vocabulary cannot carry arbitrary
/// key codes, text, paths, target PIDs or mouse coordinates from a model.
enum LocalInputOperation: String { case centerClick, spaceTap }

struct LocalInputSnapshot: Equatable {
    let instance: UUID
    let pid: Int32
    let window: Int
    let geometry: CGRect
    let point: CGPoint // AppKit screen point, fixed center
    let tick: TimeInterval
    let focused, ownsPoint, accessible, postAllowed: Bool

    func eligible(owner: Int32, now: TimeInterval) -> Bool {
        pid == owner && owner > 1 && window > 0 && focused && ownsPoint &&
        accessible && postAllowed && (0...0.5).contains(now - tick) &&
        geometry.width == 320 && geometry.height == 160 &&
        [geometry.minX, geometry.minY, geometry.maxX, geometry.maxY, point.x, point.y].allSatisfy(\.isFinite) &&
        point == CGPoint(x: geometry.midX, y: geometry.midY)
    }

    func sameTarget(_ other: Self) -> Bool {
        instance == other.instance && pid == other.pid && window == other.window &&
        geometry == other.geometry && point == other.point
    }
}

/// One local PID, one immutable target, one explicit operation, one attempt.
/// No path from this test gate to the ordinary Home workspace tool set.
@MainActor final class LocalInputGate {
    enum State: Equatable { case idle, review, reserved, attempted, confirmed, stopped, unknown }
    struct Review: Equatable {
        let id: UUID
        let operation: LocalInputOperation
        let snapshot: LocalInputSnapshot
    }
    struct Attempt {
        let id: UUID
        let operation: LocalInputOperation
        let token: Int64
    }
    private let owner: Int32
    private(set) var state: State = .idle
    private var review: Review?
    private var attempt: Attempt?
    init(owner: Int32) { self.owner = owner }

    func prepare(_ operation: LocalInputOperation, snapshot: LocalInputSnapshot, now: TimeInterval) -> Review? {
        guard state == .idle, snapshot.eligible(owner: owner, now: now) else { return nil }
        let result = Review(id: UUID(), operation: operation, snapshot: snapshot)
        state = .review; review = result
        return result
    }

    /// Consume review even on failure. Caller must sample the same real
    /// foreground fixture again immediately before posting both events.
    func consume(_ candidate: Review, current: LocalInputSnapshot, now: TimeInterval) -> Attempt? {
        guard state == .review else { return nil }
        defer { review = nil }
        guard candidate == review, (0...8).contains(now - candidate.snapshot.tick),
              current.tick > candidate.snapshot.tick, current.eligible(owner: owner, now: now),
              candidate.snapshot.sameTarget(current) else { state = .stopped; return nil }
        let result = Attempt(id: candidate.id, operation: candidate.operation, token: Int64.random(in: 1...Int64.max))
        attempt = result; state = .reserved
        return result
    }

    /// Mark the one actual system call attempt only at the final boundary.
    /// A refused reservation or failed event construction is not delivery.
    func markSubmitted(_ candidate: Attempt) -> Bool {
        guard state == .reserved else { return false }
        guard let attempt, attempt.id == candidate.id,
              attempt.token == candidate.token, attempt.operation == candidate.operation else {
            self.attempt = nil; state = .stopped
            return false
        }
        state = .attempted
        return true
    }

    /// Receiver independently observes exactly one matching down/up pair.
    /// A void CGEvent submission or drawing a label is not a receipt.
    func confirm(_ receipt: LocalInputReceipt) -> Bool {
        guard state == .attempted, let attempt, receipt.token == attempt.token,
              receipt.operation == attempt.operation, receipt.down == 1, receipt.up == 1, receipt.valid else {
            if state == .attempted { state = .unknown }
            return false
        }
        state = .confirmed
        return true
    }

    func stop() {
        if state == .attempted { state = .unknown }
        else if state == .idle || state == .review || state == .reserved { state = .stopped }
        review = nil
    }
}

struct LocalInputReceipt {
    let token: Int64
    let operation: LocalInputOperation
    var down = 0, up = 0
    var valid = true

    mutating func observe(token candidate: Int64, operation op: LocalInputOperation, pressed: Bool, eligible: Bool) {
        guard candidate == token else { return } // unrelated operator event
        guard valid, op == operation, eligible else { valid = false; return }
        if pressed && down == 0 && up == 0 { down = 1 }
        else if !pressed && down == 1 && up == 0 { up = 1 }
        else { valid = false }
    }
}
