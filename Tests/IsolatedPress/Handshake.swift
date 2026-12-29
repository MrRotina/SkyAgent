import Foundation

struct Handshake {
    let window: UUID
    let number: Int
    let center: CGPoint
    init?(_ message: String) {
        let a = message.split(separator: " ", omittingEmptySubsequences: false)
        guard message.utf8.count <= 160, a.count == 4, let id = UUID(uuidString: String(a[0])),
              let n = Int(a[1]), n > 0, n <= Int(Int32.max),
              let x = Double(a[2]), let y = Double(a[3]), x.isFinite, y.isFinite else { return nil }
        window = id
        number = n
        center = CGPoint(x: x, y: y)
    }
}
