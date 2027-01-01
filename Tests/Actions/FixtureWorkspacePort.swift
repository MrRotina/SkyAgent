import Foundation
import CoreGraphics

/// Deliberately test-only port. No AppKit, OS accessibility, input event,
/// process lookup, network, or real permission calls.
@MainActor final class FixtureWorkspacePort: WorkspacePort {
    enum Fault: Equatable { case none, missingDelivery, releaseUnknown, wrongEffect }
    enum Refused: Error { case notAuthorized, deliveryUnknown }
    struct State: Equatable {
        var marks: UInt64 = 0
        var x = 0, y = 0, line = 5, selection = 0
        var text = ""
        var modifiersHeld = false
    }
    private(set) var state = State()
    private(set) var attempts = 0
    private(set) var releaseAttempts = 0
    let ledger: WorkspaceGrantLedger
    private(set) var observation: ReviewedDispatch.Observation
    private(set) var capturedAt: TimeInterval
    private var before: State?
    let bounds = CGRect(x: 10, y: 20, width: 320, height: 160)
    private(set) var geometry = UUID(), focus = UUID()
    var trusted = true, foreground = true, unobstructed = true
    var editable = true, protectedField = false
    var grants = ReviewedTool.memory
    var fault = Fault.none
    private let clock: () -> TimeInterval
    private let now: () -> Date

    init(clock: @escaping () -> TimeInterval, now: @escaping () -> Date) {
        self.clock = clock
        self.now = now
        ledger = WorkspaceGrantLedger(tools: ReviewedTool.memory, clock: clock, now: now)
        observation = ReviewedDispatch.Observation(scope: .workspace(pid: 1234, window: 5678),
                                                    generation: UUID(), sequence: 1, timestamp: now())
        capturedAt = clock()
    }

    func observe() {
        observation = ReviewedDispatch.Observation(scope: observation.scope, generation: observation.generation,
                                                    sequence: observation.sequence + 1, timestamp: now())
        capturedAt = clock()
    }

    func moveOrFocusChange() { geometry = UUID(); focus = UUID(); observe() }

    func request(_ step: BoardTask.ReviewedStep) -> WorkspaceCommand {
        WorkspaceCommand(board: UUID(), revision: 0, approval: UUID(), frame: observation,
                         step: step, bounds: bounds, geometry: geometry, focus: focus, expires: clock() + 3)
    }

    private func proof() -> WorkspaceEndpointSnapshot {
        WorkspaceEndpointSnapshot(target: WorkspaceTarget(observation: observation, geometry: geometry,
            focus: focus, bounds: bounds, independentIdentity: true, foreground: foreground,
            unobstructed: unobstructed, trusted: trusted, editable: editable,
            protectedField: protectedField, grants: grants), capturedAt: capturedAt)
    }

    /// Represents the separate synthetic fixture-side operator approval only.
    func approve(_ request: WorkspaceCommand) -> Bool {
        ledger.prepare(request, consent: WorkspaceEndpointConsent(session: ledger.session, approval: request.approval,
                                                                  nonce: request.nonce), snapshot: proof())
    }

    func snapshot(for request: WorkspaceCommand) -> WorkspaceTarget? {
        guard ledger.command == request else { return nil }
        return proof().target
    }

    func consumeGrant(for request: WorkspaceCommand) -> Bool {
        ledger.consume(request, snapshot: proof())
    }

    func begin(_ request: WorkspaceCommand) throws {
        guard ledger.recordAttempt(request, snapshot: proof()) else { throw Refused.notAuthorized }
        attempts += 1
        before = state
        switch request.step {
        case let .click(x, y):
            state.marks += fault == .wrongEffect ? 2 : 1
            state.x = x
            state.y = y
        case let .scroll(_, _, lines):
            state.line += fault == .wrongEffect ? lines + 1 : lines
        case let .sample(text):
            state.text += fault == .wrongEffect ? "C" : text
        case .shiftRight:
            state.modifiersHeld = true
            state.selection += fault == .wrongEffect ? 2 : 1
        }
        if fault == .missingDelivery {
            // A simulated effect may already have occurred; never retry it.
            ledger.stop()
            throw Refused.deliveryUnknown
        }
        guard ledger.confirmDelivery(request, count: 1, snapshot: proof()) else {
            ledger.stop()
            throw Refused.deliveryUnknown
        }
    }

    func release(_ request: WorkspaceCommand) -> Bool {
        guard ledger.command == request else { return false }
        if ledger.released { return ledger.confirmRelease(request, confirmed: true) }
        releaseAttempts += 1
        guard fault != .releaseUnknown else {
            return ledger.confirmRelease(request, confirmed: false)
        }
        state.modifiersHeld = false
        return ledger.confirmRelease(request, confirmed: true)
    }

    func receipt(for request: WorkspaceCommand) -> WorkspaceAck? {
        ledger.receipt(request, snapshot: proof())
    }

    // Independent simulated observer derives concrete before/after effect
    // from actual fixture state, not the approved action or model output.
    func effect(for request: WorkspaceCommand, observation frame: ReviewedDispatch.Observation) -> WorkspaceEffect? {
        guard let previous = before, frame == observation else { return nil }
        let change: WorkspaceEffect.Change
        switch request.step {
        case .click:
            change = .mark(previous: previous.marks, current: state.marks, x: state.x, y: state.y)
        case .scroll:
            change = .scroll(previousLine: previous.line, currentLine: state.line)
        case let .sample(text):
            change = .insertion(previousLength: previous.text.count, currentLength: state.text.count,
                                matchedSample: state.text == previous.text + text)
        case .shiftRight:
            change = .selection(anchor: previous.selection, before: previous.selection, after: state.selection,
                                modifiersReleased: !state.modifiersHeld)
        }
        let effect = WorkspaceEffect(nonce: request.nonce, frame: frame, change: change)
        return ledger.verify(request, snapshot: proof(), effect: effect) ? effect : nil
    }

    @discardableResult func stop() -> WorkspaceCommand? { ledger.stop() }
}
