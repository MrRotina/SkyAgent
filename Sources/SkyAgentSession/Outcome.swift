import Foundation

/// Fixed numerical fixtures only. No capture or user input is used as data.
enum Outcome: Equatable {
    case changes(Int)
    case pair(Int, Int)
    case threshold(Bool)
    case delta(Int)
    case mark
    case summary

    static func expected(_ turn: Turn) -> Outcome {
        let round = turn.index / 2
        let left = 40 + round * 3
        let right = 45 + round
        switch turn.step {
        case .sample: return turn.changes.map(Outcome.changes) ?? .pair(left, right)
        case .classify: return .threshold(left >= 50)
        case .compare: return .delta(right - left)
        case .mark: return .mark
        case .summarize: return .summary
        }
    }

    var label: String {
        switch self {
        case let .changes(count): return "专用窗口变化块 " + String(count)
        case let .pair(a, b): return "合成值 A = \(a)，B = \(b)"
        case let .threshold(high): return high ? "A ≥ 50" : "A < 50"
        case let .delta(value): return "B − A = \(value)"
        case .mark: return "中心标记已验证"
        case .summary: return "汇总完成"
        }
    }
}

extension Session {
    func result(at index: Int) -> String? {
        guard index >= restored, index < completed else { return nil }
        return evidence[index - restored].outcome.label
    }

    var feedback: String? {
        guard phase == .complete, let goal = goal else { return nil }
        let prefix = restored == 0 ? "" : "存档 \(restored) 步未计入 · "
        let outcomes = evidence.map(\.outcome)
        switch goal {
        case .inspect:
            let values = outcomes.compactMap { if case let .threshold(v) = $0 { return v }; return nil }
            return prefix + "本次检查 \(values.count) 轮，A ≥ 50 共 \(values.filter { $0 }.count) 轮"
        case .compare:
            let values = outcomes.compactMap { if case let .delta(v) = $0 { return v }; return nil }
            guard let low = values.min(), let high = values.max() else { return prefix + "本次无新增比较" }
            return prefix + "本次比较 \(values.count) 轮，差值最小 \(low)，最大 \(high)"
        case .mark:
            return "内存画板中心标记已验证 1 次"
        }
    }
}
