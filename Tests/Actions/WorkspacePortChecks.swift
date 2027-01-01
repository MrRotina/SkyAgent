import Foundation

@main @MainActor enum WorkspacePortChecks {
    private final class Clock {
        var ticks = 10.0
        var date: Date { Date(timeIntervalSince1970: ticks) }
    }

    private static func fixture() -> (Clock, FixtureWorkspacePort) {
        let clock = Clock()
        return (clock, FixtureWorkspacePort(clock: { clock.ticks }, now: { clock.date }))
    }

    static func main() throws {
        for step in [BoardTask.ReviewedStep.click(20,30), .scroll(20,30,-2), .sample("A"), .shiftRight(100)] {
            let (clock, port) = fixture()
            let request = port.request(step)
            let before = port.state
            precondition(port.snapshot(for: request) == nil && !port.consumeGrant(for: request))
            precondition(port.approve(request))
            precondition(port.snapshot(for: request)?.observation == request.frame)
            precondition(port.consumeGrant(for: request))
            try port.begin(request)
            precondition(port.attempts == 1 && port.state != before)
            precondition(port.receipt(for: request) == nil)
            do { try port.begin(request); fatalError("duplicate begin") } catch {}
            precondition(port.attempts == 1)
            if case .shiftRight = step { precondition(port.state.modifiersHeld) }
            precondition(port.release(request) && port.release(request) && port.releaseAttempts == 1)
            precondition(!port.state.modifiersHeld)
            let ack = port.receipt(for: request)
            precondition(ack?.command == request && ack?.released == true && ack?.count == 1)
            clock.ticks += 0.6
            port.observe()
            guard let effect = port.effect(for: request, observation: port.observation) else {
                fatalError("missing fixture-derived effect")
            }
            precondition(effect.verifies(step) && port.ledger.phase == .verified)
            precondition(!port.approve(request))
        }
        print("PASS independent synthetic WorkspacePort grant → attempt → effect → release → receipt → fresh proof, all four shapes")

        for failure in ["moveBeforeConsume", "moveBeforeBegin", "stopBeforeBegin", "expired", "protectedField", "missingDelivery", "releaseUnknown", "wrongEffect", "lostFocusAfterAck"] {
            let (clock, port) = fixture()
            let request = port.request(failure == "protectedField" || failure == "releaseUnknown" ? .shiftRight(100) : .click(20,30))
            precondition(port.approve(request))
            if failure == "moveBeforeConsume" {
                clock.ticks += 0.1
                port.moveOrFocusChange()
                precondition(!port.consumeGrant(for: request) && port.attempts == 0)
                continue
            }
            precondition(port.consumeGrant(for: request))
            switch failure {
            case "moveBeforeBegin":
                clock.ticks += 0.1
                port.moveOrFocusChange()
            case "stopBeforeBegin": port.stop()
            case "expired": clock.ticks += 4
            case "protectedField": port.protectedField = true
            default: break
            }
            if ["moveBeforeBegin", "stopBeforeBegin", "expired", "protectedField"].contains(failure) {
                do { try port.begin(request); fatalError(failure) } catch {}
                precondition(port.attempts == 0 && port.ledger.released)
                precondition(port.receipt(for: request) == nil)
                continue
            }
            if failure == "missingDelivery" {
                port.fault = .missingDelivery
                do { try port.begin(request); fatalError(failure) } catch {}
                precondition(port.attempts == 1 && port.stop() == request)
                precondition(port.release(request) && port.receipt(for: request) == nil)
                precondition(!port.approve(request) && port.state.marks == 1)
                continue
            }
            if failure == "wrongEffect" { port.fault = .wrongEffect }
            try port.begin(request)
            if failure == "releaseUnknown" {
                port.fault = .releaseUnknown
                precondition(!port.release(request) && !port.ledger.released && port.state.modifiersHeld)
                let other = port.request(.click(1,1))
                precondition(!port.release(other) && port.state.modifiersHeld)
                precondition(port.stop() == request)
                port.fault = .none
                precondition(port.release(request) && !port.state.modifiersHeld)
                precondition(port.receipt(for: request) == nil && !port.approve(request))
                continue
            }
            precondition(port.release(request) && port.receipt(for: request) != nil)
            if failure == "lostFocusAfterAck" { port.foreground = false }
            clock.ticks += 0.6
            port.observe()
            precondition(port.effect(for: request, observation: port.observation) == nil)
            precondition(port.ledger.phase == .revoked && port.ledger.released)
        }
        print("PASS nine fixture-side fault paths, actual in-memory state retained, no retry or false success")
        precondition(ReviewedTool.workspaceSystem.isEmpty)
        print("PASS production workspace delivery still unavailable; test-only port not linked to app")
    }
}
