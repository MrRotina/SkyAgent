import Foundation

@main enum PreflightChecks {
    static func main() {
        let id = UUID(), pin = String(repeating: "a", count: 40)
        let request = ClickTargetPreflight(ticket: id, digest: pin)!
        let success = Data(request.line(ax: true, post: true).utf8)
        func result(_ bytes: Data, _ status: Int32 = 0, _ elapsed: Double = 0.25) -> ClickTargetPreflight.Result {
            request.evaluate(bytes, status: status, elapsed: elapsed)
        }
        precondition(result(success) == .allowed)
        precondition(result(Data(request.line(ax: false, post: true).utf8)) == .missingAX)
        precondition(result(Data(request.line(ax: true, post: false).utf8)) == .missingPost)
        precondition(result(Data(request.line(ax: false, post: false).utf8)) == .missingBoth)
        let stale = ClickTargetPreflight(ticket: UUID(), digest: pin)!
        let replaced = ClickTargetPreflight(ticket: id, digest: String(repeating: "b", count: 40))!
        for invalid in [Data(), Data("AX true post true\n".utf8), success + success,
                        Data(stale.line(ax: true, post: true).utf8),
                        Data(replaced.line(ax: true, post: true).utf8), Data(success.dropLast()),
                        success + Data([0])] {
            precondition(result(invalid) == .invalid)
        }
        for t in [-1.0, 6.0, .nan, .infinity] {
            precondition(result(success, 0, t) == .invalid)
        }
        precondition(result(success, 1) == .invalid)
        precondition(ClickTargetPreflight(ticket: id, digest: String(repeating: "g", count: 40)) == nil)
        precondition(!ClickTargetPolicy.nativeEnabled)
        print("PASS locked policy, four trust outcomes, independent ticket/pin, framing, exit and deadline")
    }
}
