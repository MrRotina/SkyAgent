import Foundation

/// Ephemeral local grounding. No image, raw observation, PID or transcript
/// passes into a layout provider. An operator reviews the interpreted program.
public struct WindowInstruction {
    public typealias Resolver = @MainActor (String) throws -> WindowInstruction
    public enum Failure: Error {
        case stale, ambiguous, missing, unsupported
        var hint: String {
            switch self {
            case .stale: return "窗口或观察已变化，请等待新画面。"
            case .ambiguous: return "有多个相同或重叠的目标，请指定左侧、右侧或更完整的名称。"
            case .missing: return "当前识别区域找不到完整目标，请检查文字、大小写和识别区域。"
            case .unsupported: return "没能安全理解全部步骤。请明确目标和操作，仅支持点击、向下滚动 1–8 行或输入样本 A/B。"
            }
        }
    }

    let canonical: String
    let source: UUID
    let sequence: Int
    let timestamp: Date
    private let window: WorkspaceReading.Window
    // Only aliases, geometry and counters survive local interpretation.
    let baseline: WorkspaceReading

    /// Never let the sheet retarget a newly selected source or an earlier frame.
    func bind(_ feed: WindowQuery.Feed?) -> WindowQuery.Feed {
        { query in
            guard let current = feed?(query), current.source == source, current.window == window,
                  current.sequence >= sequence, current.timestamp >= timestamp,
                  (current.sequence == sequence) == (current.timestamp == timestamp) else { return nil }
            return current
        }
    }

    @MainActor public init(text: String, labels: [String], feed: WindowQuery.Feed,
                           now: Date = Date()) throws {
        let interpreted = WindowQuery.handles(text) ? text : try Self.interpret(text, labels: labels)
        guard let query = WindowQuery(interpreted) else { throw Failure.unsupported }
        guard let frame = feed(query), let window = frame.window, frame.sequence > 0,
              (0...1).contains(now.timeIntervalSince(frame.timestamp)) else { throw Failure.stale }
        for goal in query.program.goals {
            let matches = frame.regions.filter { $0.label == goal.label }
            guard matches.count <= 1 else { throw Failure.ambiguous }
            guard frame.target(goal.label) != nil else { throw Failure.missing }
        }
        guard query.program.ordered(from: 0, in: frame) != nil else { throw Failure.ambiguous }
        baseline = frame
        canonical = interpreted
        source = frame.source
        sequence = frame.sequence
        timestamp = frame.timestamp
        self.window = window
    }

    /// Extract spans using visible labels, then reduce the surrounding words.
    /// Never treat OCR as a verb or infer a missing target from screen order.
    static func interpret(_ input: String, labels: [String]) throws -> String {
        guard (1...400).contains(input.utf8.count), labels.count <= 64,
              !input.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !WindowQuery.handles(input) else { throw Failure.unsupported }
        let text = input.precomposedStringWithCanonicalMapping
        guard !["不要", "禁止", "取消", "除非", "别点", "停止", "跳过"].contains(where: text.contains)
        else { throw Failure.unsupported }
        var spans = [Range<String.Index>]()
        for label in Set(labels.compactMap(WindowQuery.normalized)) {
            guard label.count >= 2 else { continue }
            var start = text.startIndex
            while start < text.endIndex, let hit = text.range(of: label, options: .literal, range: start..<text.endIndex) {
                guard spans.count < 32 else { throw Failure.ambiguous }
                spans.append(hit)
                start = hit.upperBound
            }
        }
        guard !spans.isEmpty else { throw Failure.missing }
        spans.sort { $0.lowerBound < $1.lowerBound }
        guard !zip(spans, spans.dropFirst()).contains(where: { $0.overlaps($1) }) else { throw Failure.ambiguous }
        guard spans.count <= 4 else { throw Failure.unsupported }
        func compact(_ s: Substring) -> String { s.replacingOccurrences(of: " ", with: "") }
        var before = compact(text[..<spans[0].lowerBound])
        if ["请从左到右依次点击","从左到右依次点击","请按从左到右点击","从左到右点击"].contains(before) {
            guard spans.count >= 2, ["","。"].contains(compact(text[spans.last!.upperBound...])) else { throw Failure.unsupported }
            for (a,b) in zip(spans, spans.dropFirst()) {
                guard ["、","和","，",","].contains(compact(text[a.upperBound..<b.lowerBound])) else { throw Failure.unsupported }
            }
            return "从左到右：" + spans.map { "点击「" + String(text[$0]) + "」" }.joined(separator: "；")
        }
        var output = [String]()
        for (i, span) in spans.enumerated() {
            var tail = compact(text[span.upperBound..<(i+1 < spans.count ? spans[i+1].lowerBound : text.endIndex)])
            var next = ""
            if i+1 < spans.count {
                let separators = ["，然后","，接着","，最后","，再","然后","接着","最后","再","；","，",",",";","并且"]
                let splits = separators.compactMap { tail.range(of: $0) }
                guard let split = splits.min(by: { $0.lowerBound < $1.lowerBound }) else { throw Failure.unsupported }
                next = String(tail[split.upperBound...])
                tail = String(tail[..<split.lowerBound])
            } else if tail.last == "。" { tail.removeLast() }
            if i == 0 {
                for word in ["请","帮我","先"] where before.hasPrefix(word) { before.removeFirst(word.count) }
            }
            let zone = ["左侧","右侧","上方","下方"].first { before.hasSuffix($0) } ?? ""
            before.removeLast(zone.count)
            let direct = ["点击","点一下","点开","打开","查看","选择","选取","点","进入"].contains(before)
            let contextual = ["在","到","把","给","在窗口中","在窗口的",""].contains(before)
            guard direct || contextual else { throw Failure.unsupported }
            let label = String(text[span])
            let command = "点击" + zone + "「" + label + "」"
            if tail.isEmpty {
                guard direct else { throw Failure.unsupported }
                output.append(command)
            } else {
                for word in ["里面","里","中","后","并"] where tail.hasPrefix(word) { tail.removeFirst(word.count) }
                if let verb = ["输入","填入","键入"].first(where: { tail.hasPrefix($0) }) {
                    let rest = String(tail.dropFirst(verb.count))
                    guard ["A","B","A并选中","B并选中","A选中","B选中"].contains(rest) else { throw Failure.unsupported }
                    output.append(command + "输入" + rest.replacingOccurrences(of: "并", with: ""))
                } else {
                    guard let verb = ["向下滚动","向下翻","向下滚","下滚","滚动"].first(where: { tail.hasPrefix($0) }),
                          tail.hasSuffix("行") else { throw Failure.unsupported }
                    let number = String(tail.dropFirst(verb.count).dropLast())
                    let chinese = ["一","二","三","四","五","六","七","八"]
                    guard let count = chinese.firstIndex(of: number).map({ $0 + 1 }) ?? Int(number),
                          (1...8).contains(count), number == String(count) || number == chinese[count-1]
                    else { throw Failure.unsupported }
                    output.append(command + "滚动" + String(count) + "行")
                }
            }
            before = next
        }
        return output.joined(separator: "；")
    }
}
