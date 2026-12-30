import Foundation

/// Local query for one already selected window. Only aliases and normalized
/// rectangles enter WorkspaceReading. No OCR text enters layout requests.
public struct WindowQuery {
    public typealias Feed = @MainActor (WindowQuery) -> WorkspaceReading?
    enum Zone: String {
        case whole = "", left = "左侧", right = "右侧", upper = "上方", lower = "下方"

        func contains(_ box: CGRect) -> Bool {
            switch self {
            case .whole: return true
            case .left: return box.maxX <= 0.5
            case .right: return box.minX >= 0.5
            case .upper: return box.maxY <= 0.5
            case .lower: return box.minY >= 0.5
            }
        }
    }

    struct Selector: Equatable {
        let name: String
        let zone: Zone
        let alias: WorkspaceReading.Label
        var title: String { zone.rawValue + "「" + name + "」" }
    }

    private let selectors: [Selector]
    let program: WorkspaceProgram
    static func handles(_ text: String) -> Bool { text.contains("「") || text.contains("」") }

    /// A quoted label is data, never a command. Delimiters inside a name
    /// cannot create another action. Limit the total program before staging.
    init?(_ text: String) {
        guard text.utf8.count <= 400, !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        var names = [Selector]()
        var goals = [WorkspaceGoal]()
        let aliases: [WorkspaceReading.Label] = [.first, .second, .third, .fourth]
        let prefix = "从左到右："
        let spatial = text.hasPrefix(prefix)
        let body = spatial ? String(text.dropFirst(prefix.count)) : text
        for clause in body.components(separatedBy: "；") {
            let pieces = clause.trimmingCharacters(in: .whitespaces).components(separatedBy: "「")
            guard pieces.count == 2, pieces[0].hasPrefix("点击"),
                  let zone = Zone(rawValue: String(pieces[0].dropFirst(2))) else { return nil }
            let rest = pieces[1].components(separatedBy: "」")
            guard rest.count == 2, let name = Self.normalized(rest[0]), goals.count < 4 else { return nil }
            let intent: WorkspaceGoal.Intent
            let suffix = rest[1].trimmingCharacters(in: .whitespaces)
            if suffix.isEmpty { intent = .click }
            else if suffix.hasPrefix("滚动"), suffix.hasSuffix("行"),
                    let n = Int(suffix.dropFirst(2).dropLast()), (1...8).contains(n), suffix == "滚动\(n)行" {
                intent = .scroll(n)
            } else if ["输入A","输入B","输入A选中","输入B选中"].contains(suffix) {
                intent = .enter(suffix.hasPrefix("输入A") ? "A" : "B", suffix.hasSuffix("选中"))
            } else { return nil }
            // Multiple mentions of one name need disjoint zones, never a
            // whole-window fallback or two actions competing for one hit.
            for prior in names where prior.name == name {
                switch (prior.zone, zone) {
                case (.left,.right), (.right,.left), (.upper,.lower), (.lower,.upper): break
                default: return nil
                }
            }
            let slot = aliases[goals.count]
            names.append(.init(name: name, zone: zone, alias: slot))
            goals.append(WorkspaceGoal(slot: slot, intent: intent))
        }
        if spatial && (goals.count < 2 || goals.contains(where: { $0.intent != .click })) { return nil }
        guard let program = WorkspaceProgram(windowGoals: goals, spatial: spatial) else { return nil }
        self.program = program
        selectors = names
    }

    static func normalized(_ input: String) -> String? {
        guard input.utf8.count <= 96 else { return nil }
        let value = input.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
        guard (1...32).contains(value.count),
              value.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " -_./".unicodeScalars.contains($0) })
        else { return nil }
        return value
    }

    func title(_ label: WorkspaceReading.Label) -> String {
        selectors.first { $0.alias == label }?.title ?? label.title
    }

    /// Input must already have passed the local perception privacy filter.
    public func regions(_ items: [(String, CGRect, Float)]) -> [WorkspaceReading.Region]? {
        guard items.count <= 64 else { return nil }
        var result = [WorkspaceReading.Region]()
        for (i,item) in items.enumerated() {
            guard let name = Self.normalized(item.0) else { continue }
            for selector in selectors where selector.name == name && selector.zone.contains(item.1) {
                guard !items.indices.contains(where: { $0 != i && items[$0].1.intersects(item.1) }),
                      result.count < 12 else { return nil }
                result.append(.init(slot: selector.alias, bounds: item.1, confidence: item.2))
            }
        }
        return result
    }
}
