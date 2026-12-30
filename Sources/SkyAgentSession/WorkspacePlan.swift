import Foundation

/// Only known labels cross the perception boundary. Never keep a transcript.
public struct WorkspaceReading {
    public enum Label: String {
        case search = "SEARCH", filter = "FILTER", details = "DETAILS"
        case first, second, third, fourth
        var isSlot: Bool {
            switch self {
            case .search, .filter, .details: return false
            default: return true
            }
        }
        var title: String {
            switch self { case .search: return "搜索"; case .filter: return "筛选"; case .details: return "详情"
            case .first: return "目标一"
            case .second: return "目标二"
            case .third: return "目标三"
            case .fourth: return "目标四"
            }
        }
    }
    public struct Region {
        let label: Label
        let bounds: CGRect
        let confidence: Float
        init(slot: Label, bounds: CGRect, confidence: Float) {
            self.label = slot
            self.bounds = bounds
            self.confidence = confidence
        }
        public init?(text: String, bounds: CGRect, confidence: Float) {
            guard text.utf8.count <= 16, let label = Label(rawValue: text.uppercased()), !label.isSlot else { return nil }
            self.label = label
            self.bounds = bounds
            self.confidence = confidence
        }
    }
    public struct Window: Equatable {
        let pid: Int32
        let number: UInt32
        let bounds: CGRect
        public init?(pid: Int32, number: UInt32, bounds: CGRect) {
            guard pid > 1, number > 0, bounds.minX.isFinite, bounds.minY.isFinite,
                  bounds.maxX.isFinite, bounds.maxY.isFinite,
                  bounds.size.width > 0, bounds.size.height > 0 else { return nil }
            self.pid = pid
            self.number = number
            self.bounds = bounds
        }
    }
    let window: Window?
    let source: UUID
    let sequence: Int
    let timestamp: Date
    // Local diagnostics only. AdviceInput selects labels, never these counters.
    public struct Counters {
        let overwritten, conversions, replaced, failed: UInt64
        public init(overwritten: UInt64, conversions: UInt64, replaced: UInt64, failed: UInt64) {
            self.overwritten = overwritten
            self.conversions = conversions
            self.replaced = replaced
            self.failed = failed
        }
    }
    let counters: Counters?
    let losses: UInt64
    let regions: [Region]
    public init(source: UUID, sequence: Int, timestamp: Date, losses: UInt64, window: Window? = nil, counters: Counters? = nil, regions: [Region]) {
        self.counters = counters
        self.window = window
        self.source = source
        self.sequence = sequence
        self.timestamp = timestamp
        self.losses = losses
        self.regions = regions
    }

    public func matches(sequence: Int, timestamp: Date) -> Bool {
        self.sequence == sequence && self.timestamp == timestamp
    }

    func target(_ label: Label) -> CGRect? {
        guard regions.count <= 12 else { return nil }
        let matches = regions.filter { $0.label == label }
        guard matches.count == 1, let region = matches.first, (0.75...1).contains(region.confidence)
        else { return nil }
        let box = region.bounds
        guard box.origin.x >= 0, box.origin.y >= 0, box.maxX <= 1, box.maxY <= 1,
              box.size.width >= 0.02, box.size.height >= 0.02,
              box.size.width <= 0.6, box.size.height <= 0.4,
              !regions.contains(where: { $0.label != label && $0.bounds.intersects(box) })
        else { return nil }
        return box
    }
}

public typealias WorkspaceFeed = @MainActor () -> WorkspaceReading?

struct WorkspaceGoal: Equatable {
    enum Intent: Equatable { case click, scroll(Int), enter(String, Bool) }
    let label: WorkspaceReading.Label
    let intent: Intent

    init(slot: WorkspaceReading.Label, intent: Intent) {
        self.label = slot
        self.intent = intent
    }

    init?(_ text: String) {
        guard text.utf8.count <= 80 else { return nil }
        let words = text.components(separatedBy: " ")
        guard words.count >= 2, words[0] == "点击" else { return nil }
        switch words[1] {
        case "搜索": label = .search
        case "筛选": label = .filter
        case "详情": label = .details
        default: return nil
        }
        if words.count == 2 { intent = .click; return }
        guard words.count == 4 || words.count == 5 else { return nil }
        if words[2] == "滚动", words.count == 4, let n = Int(words[3]),
           String(n) == words[3], (1...8).contains(n) { intent = .scroll(n); return }
        guard label == .search, words[2] == "输入", ["A","B"].contains(words[3]),
              words.count == 4 || words[4] == "选中" else { return nil }
        intent = .enter(words[3], words.count == 5)
    }
}

/// A planner may suggest a point and an intent but cannot choose its own target or executor.
struct WorkspacePlan: Equatable {
    let source: UUID
    let sequence: Int
    let goal: WorkspaceGoal
    let x, y: Int
    var steps: [String] {
        var list = ["点击\(goal.label.title) (\(x), \(y))"]
        switch goal.intent {
        case .click: break
        case .scroll(let lines): list.append("滚动 \(lines) 行")
        case .enter(let sample, let select):
            list.append("输入样本 \(sample)")
            if select { list.append("Shift + → 100 毫秒") }
        }
        return list
    }

    static func local(_ goal: WorkspaceGoal, _ reading: WorkspaceReading) -> Self? {
        guard let box = reading.target(goal.label) else { return nil }
        return Self(source: reading.source, sequence: reading.sequence, goal: goal,
                    x: Int(box.midX * 320), y: Int(box.midY * 160))
    }

    func matches(_ reading: WorkspaceReading) -> Bool {
        guard source == reading.source, let box = reading.target(goal.label) else { return false }
        let point = CGPoint(x: (Double(x)+0.5)/320, y: (Double(y)+0.5)/160)
        return box.contains(point) && abs(point.x - box.midX) <= 0.02 && abs(point.y - box.midY) <= 0.02
    }
}
