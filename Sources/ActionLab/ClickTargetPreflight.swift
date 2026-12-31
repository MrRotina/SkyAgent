import Foundation

/// Correlates a one-off check with the sealed controller. This record alone
/// cannot authorize a post. The controller rechecks live OS trust at commit.
struct ClickTargetPreflight {
    let ticket: UUID
    let digest: String

    init?(ticket: UUID, digest: String) {
        guard digest.utf8.count == 40, digest.utf8.allSatisfy({
            (48...57).contains($0) || (97...102).contains($0)
        }) else { return nil }
        self.ticket = ticket
        self.digest = digest
    }

    func line(ax: Bool, post: Bool) -> String {
        "P1 \(ticket.uuidString) \(digest) AX \(ax) post \(post)\n"
    }

    enum Result: Equatable { case allowed, missingAX, missingPost, missingBoth, invalid }

    func evaluate(_ bytes: Data, status: Int32, elapsed: TimeInterval) -> Result {
        guard status == 0, (0..<6).contains(elapsed), bytes.count <= 128 else { return .invalid }
        for ax in [true, false] {
            for post in [true, false] where bytes == Data(line(ax: ax, post: post).utf8) {
                if !ax { return post ? .missingAX : .missingBoth }
                return post ? .allowed : .missingPost
            }
        }
        return .invalid
    }
}
