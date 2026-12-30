#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation

/// Parse the entire request before allowing any prefix to be staged.
/// Only the canonical, bounded intents survive parsing.
struct WorkspaceProgram {
    private(set) var goals: [WorkspaceGoal]
    // A condition is a local restriction on one goal. No negative OCR
    // inference, time-based approval or arbitrary predicate is supported.
    struct Condition {
        let subject: WorkspaceReading.Label
        let right: WorkspaceReading.Label?

        var title: String {
            guard let right = right else { return subject.title + "可见" }
            return subject.title + "在" + right.title + "左侧"
        }

        init?(_ expression: String) {
            let labels: [WorkspaceReading.Label] = [.search, .filter, .details]
            guard let label = labels.first(where: { expression.hasPrefix($0.title) }) else { return nil }
            subject = label
            let rest = expression.dropFirst(label.title.count)
            if rest == "可见" { right = nil; return }
            guard let other = labels.first(where: { rest == "在" + $0.title + "左侧" }),
                  other != label else { return nil }
            right = other
        }

        func holds(_ frame: WorkspaceReading) -> Bool {
            guard let box = frame.target(subject) else { return false }
            guard let right = right else { return true }
            guard let reference = frame.target(right) else { return false }
            return box.maxX < reference.minX
        }
    }

    private var conditions: [Condition?]
    func condition(at index: Int) -> Condition? {
        conditions.indices.contains(index) ? conditions[index] : nil
    }

    var itinerary: [String] {
        goals.enumerated().map { i, goal in
            guard let rule = condition(at: i) else { return goal.summary }
            return "当" + rule.title + "时 · " + goal.summary
        }
    }

    let byPosition: Bool
    let actionCount: Int

    static func handles(_ text: String) -> Bool {
        ["当", "从左到右点击", "点击", "先", "搜索", "筛选", "查看", "打开", "详情", "查找", "在搜索框", "选择"].contains { text.hasPrefix($0) }
    }

    init?(windowGoals: [WorkspaceGoal], spatial: Bool = false) {
        guard (1...4).contains(windowGoals.count), windowGoals.allSatisfy({ $0.label.isSlot }) else { return nil }
        goals = windowGoals
        conditions = Array(repeating: nil, count: goals.count)
        byPosition = spatial
        actionCount = goals.reduce(0) { $0 + $1.actionCount }
        guard actionCount <= 8 else { return nil }
    }

    init?(_ input: String) {
        guard input.utf8.count <= 300, !input.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        var text = input.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("。") { text.removeLast() }
        let prefix = "从左到右点击"
        byPosition = text.hasPrefix(prefix)
        if byPosition {
            let names = text.dropFirst(prefix.count).components(separatedBy: "、").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard (2...3).contains(names.count), names.allSatisfy({ ["搜索","筛选","详情"].contains($0) })
            else { return nil }
            text = names.map { "点击 " + $0 }.joined(separator: "；")
        }
        if text.hasPrefix("先") { text.removeFirst() }
        for join in ["，然后","，接着","，最后","，再","然后","接着","最后","再","，",",","；",";","→"] {
            text = text.replacingOccurrences(of: join, with: "|")
        }
        guard !input.contains("|") else { return nil }
        let clauses = text.components(separatedBy: "|")
        guard (1...4).contains(clauses.count) else { return nil }
        var result = [WorkspaceGoal]()
        conditions = []
        var count = 0
        for clause in clauses {
            var value = clause.trimmingCharacters(in: .whitespaces)
            var rule: Condition?
            if value.hasPrefix("当") {
                let parts = value.dropFirst().components(separatedBy: "时")
                guard !byPosition, parts.count == 2, let parsed = Condition(parts[0]) else { return nil }
                rule = parsed
                value = parts[1].trimmingCharacters(in: .whitespaces)
            }
            conditions.append(rule)
            guard let goal = WorkspaceGoal(value) ?? Self.phrase(value),
                  !result.contains(goal) else { return nil }
            result.append(goal)
            count += goal.actionCount
        }
        guard count <= 8 else { return nil }
        goals = result
        actionCount = count
    }

    init?(preserving prefix: [WorkspaceGoal], remaining: String) {
        guard let suffix = WorkspaceProgram(remaining) else { return nil }
        let combined = prefix + suffix.goals
        guard combined.count <= 4, !suffix.goals.contains(where: prefix.contains) else { return nil }
        byPosition = suffix.byPosition
        conditions = Array(repeating: nil, count: prefix.count) + suffix.conditions
        goals = combined
        actionCount = combined.reduce(0) { $0 + $1.actionCount }
        guard actionCount <= 8 else { return nil }
    }

    /// Only explicit spatial requests may reorder the unfinished suffix.
    /// Refuse ambiguous columns instead of assuming OCR array order.
    func ordered(from index: Int, in frame: WorkspaceReading) -> Self? {
        guard goals.indices.contains(index), condition(at: index)?.holds(frame) != false else { return nil }
        guard byPosition else { return self }
        var matches = [(WorkspaceGoal, CGRect)]()
        for goal in goals.dropFirst(index) {
            guard let bounds = frame.target(goal.label) else { return nil }
            matches.append((goal, bounds))
        }
        matches.sort { $0.1.minX < $1.1.minX }
        for (a,b) in zip(matches, matches.dropFirst()) where a.1.maxX >= b.1.minX { return nil }
        var result = self
        result.goals = Array(goals.prefix(index)) + matches.map { $0.0 }
        return result
    }

    private static func phrase(_ value: String) -> WorkspaceGoal? {
        // No arbitrary suffix, model text or user-supplied keystrokes.
        let compact = value.replacingOccurrences(of: " ", with: "")
        for sample in ["A","B"] {
            for verb in ["搜索","查找","在搜索框输入","点击搜索输入"] {
                let stem = verb + sample
                if compact == stem { return WorkspaceGoal("点击 搜索 输入 " + sample) }
                if compact == stem + "选中" || compact == stem + "并选中" {
                    return WorkspaceGoal("点击 搜索 输入 " + sample + " 选中")
                }
            }
        }
        for name in ["搜索","筛选","详情"] {
            for verb in ["", "点击","打开","查看","选择"] {
                let stem = verb + name
                if compact == stem { return WorkspaceGoal("点击 " + name) }
                guard compact.hasPrefix(stem) else { continue }
                let suffix = compact.dropFirst(stem.count)
                for direction in ["滚动","向下滚动","并滚动","并向下滚动"] where suffix.hasPrefix(direction) {
                    var count = suffix.dropFirst(direction.count)
                    if count.last == "行" { count = count.dropLast() }
                    return WorkspaceGoal("点击 " + name + " 滚动 " + count)
                }
            }
        }
        return nil
    }
}

extension WorkspaceGoal {
    var tools: [ReviewedTool] {
        switch intent {
        case .click: return [.click]
        case .scroll: return [.click, .scroll]
        case .enter(_, let select): return select ? [.click, .type, .shiftRight] : [.click, .type]
        }
    }
    var actionCount: Int { tools.count }

    var summary: String {
        switch intent {
        case .click: return label.title
        case .scroll(let lines): return label.title + " · 滚动 \(lines) 行"
        case .enter(let sample, let select): return label.title + " · 输入 " + sample + (select ? " · 选中" : "")
        }
    }
}

/// Only a sanitized layout and already verified progress cross this interface.
struct LayoutRequest {
    let ticket = UUID()
    let frame = UUID()
    let reading: WorkspaceReading
    let program: WorkspaceProgram
    let index: Int
    let prior: [WorkspaceReceipt]
    let capabilities: Set<ReviewedTool>

    init(reading: WorkspaceReading, program: WorkspaceProgram, index: Int, prior: [WorkspaceReceipt],
         capabilities: Set<ReviewedTool> = ReviewedTool.memory) {
        // Window identity stays with the local review and execution checks.
        // The provider receives aliases, geometry and opaque task/frame IDs.
        self.reading = program.goals.contains(where: { $0.label.isSlot })
            ? WorkspaceReading(source: reading.source, sequence: reading.sequence, timestamp: reading.timestamp,
                losses: 0, regions: reading.regions.filter { $0.label.isSlot })
            : reading
        self.program = program
        self.index = index
        self.prior = prior
        self.capabilities = capabilities.intersection(ReviewedTool.memory)
    }

    var supported: Bool {
        guard program.goals.indices.contains(index), index == prior.count,
              program.condition(at: index)?.holds(reading) != false else { return false }
        return program.goals[index...].allSatisfy { capabilities.isSuperset(of: $0.tools) }
    }
}

struct WorkspaceReceipt {
    let target: WorkspaceGoal
    let source: UUID
    let sequence: Int
    let board: UUID
    let revision: UInt64
    let feedback: String
}

protocol LayoutProvider {
    var capabilities: Set<ReviewedTool> { get }
    func propose(_ request: LayoutRequest) throws -> Data
}

extension LayoutProvider {
    var capabilities: Set<ReviewedTool> { ReviewedTool.memory }
}

struct LocalLayoutProvider: LayoutProvider {
    func propose(_ request: LayoutRequest) throws -> Data {
        guard request.supported else { throw LayoutError.missing }
        let goal = request.program.goals[request.index]
        guard let candidate = WorkspacePlan.local(goal, request.reading) else { throw LayoutError.missing }
        return try candidate.proposal(request).canonical()
    }
}

enum LayoutError: Error { case missing }

extension WorkspacePlan {
    func proposal(_ request: LayoutRequest) -> VisualProposal {
        var commands = [VisualProposal.Command(op: "click", x: x, y: y)]
        switch goal.intent {
        case .click: break
        case .scroll(let lines): commands.append(.init(op: "scroll", x: x, y: y, lines: lines))
        case .enter(let sample, let select):
            commands.append(.init(op: "type", text: sample))
            if select { commands.append(.init(op: "shiftRight", ms: 100)) }
        }
        return VisualProposal(scope: "memory-v1", ticket: request.ticket, source: source,
                              frame: request.frame, commands: commands)
    }

    static func checked(_ request: LayoutRequest, provider: LayoutProvider) -> WorkspacePlan? {
        guard request.supported, provider.capabilities.isSuperset(of: request.capabilities)
        else { return nil }
        var sequence = 0
        var revision: UInt64 = 0
        for (index, receipt) in request.prior.enumerated() {
            revision += UInt64(receipt.target.actionCount)
            guard receipt.source == request.reading.source, receipt.target == request.program.goals[index],
                  receipt.sequence > sequence, receipt.revision == revision,
                  receipt.board == request.prior.first?.board else { return nil }
            sequence = receipt.sequence
        }
        guard request.reading.sequence > sequence,
              let expected = local(request.program.goals[request.index], request.reading),
              let data = try? provider.propose(request), data.count <= 2048,
              let reply = try? JSONDecoder().decode(VisualProposal.self, from: data),
              let canonical = try? reply.canonical(), data == canonical,
              let approved = try? expected.proposal(request).canonical(), canonical == approved else { return nil }
        return expected
    }
}
