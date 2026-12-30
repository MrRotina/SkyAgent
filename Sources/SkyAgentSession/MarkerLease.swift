#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation

/// A color ordering observed on a dedicated helper. Never holds image data.
@MainActor public final class MarkerLease {
    public private(set) var redLeft: Bool
    private let epoch: UUID
    private let attached: @MainActor () -> Bool
    private var arrival: TimeInterval
    public enum Cause: String {
        case stopped = "采集停止或计划已撤销"
        case detached = "来源或预览帧已失效"
        case replaced = "预览邮箱发生覆盖"
        case conversion = "捕获帧转换失败"
        case stale = "超过两秒未收到有效帧"
        case order = "帧时间异常或重复"
        case unreadable = "当前帧无法定位标记"
        case moved = "标记位置已变化，原确认失效"
        case expired = "审核已超时"
    }
    public private(set) var cause: Cause?
    public var lossCause: (() -> Cause?)?
    private var revoked: Bool { cause != nil }

    public init(epoch: UUID, redLeft: Bool, arrival: TimeInterval, attached: @escaping @MainActor () -> Bool) {
        self.epoch = epoch
        self.redLeft = redLeft
        self.arrival = arrival
        self.attached = attached
    }

    private var replaceOnce: (() -> Bool)?
    private var used = false
    private weak var pending: ProposalReview?

    public func revoke(_ reason: Cause = .stopped) {
        guard !revoked else { return }
        cause = reason
        lossCause = nil
        replaceOnce = nil
        pending?.stop()
    }

    public func valid(_ now: TimeInterval) -> Bool {
        guard !revoked else { return false }
        if !attached() { revoke(lossCause?() ?? .detached) }
        else if now < arrival { revoke(.order) }
        else if !(0...2).contains(now - arrival) { revoke(.stale) }
        return !revoked
    }

    public func observe(epoch: UUID, redLeft: Bool?, arrival: TimeInterval, now: TimeInterval) {
        guard valid(now), self.epoch == epoch else { revoke(.detached); return }
        guard let side = redLeft else { revoke(.unreadable); return }
        guard arrival > self.arrival, arrival <= now else { revoke(.order); return }
        self.arrival = arrival
        guard side != self.redLeft else { return }
        guard let replace = replaceOnce, let old = pending, old.phase == .review,
              old.receipts.isEmpty, !old.draining, old.released else { revoke(.moved); return }
        guard (0..<10).contains(now - old.captured) else { revoke(.expired); return }
        replaceOnce = nil
        old.stop()
        self.redLeft = side
        if !replace() { revoke(.moved) }
    }
}

public typealias MarkerSource = @MainActor () -> MarkerLease?

extension MarkerLease {
    /// The original sample fixes the side. Subsequent frames can only veto it.
    public func stage(_ goal: String, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                      preview: (Int, Int, Int?) -> Void) -> ProposalReview? {
        guard !used, valid(clock()) else { return nil }
        used = true
        return propose(goal, origin: arrival, clock: clock, preview: preview)
    }

    /// Opt-in local replanning. A change consumes the only replacement allowance.
    /// Never reuse a ticket, extend a deadline or confirm a proposal here.
    public func follow(_ goal: String, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                       present: @escaping @MainActor (ProposalReview, Int, Int, Int?) -> Void) {
        guard !used, valid(clock()) else { return }
        used = true
        let origin = arrival
        let offer = { [weak self] () -> Bool in
            guard let self = self, self.valid(clock()), (0..<10).contains(clock() - origin) else { return false }
            var point: (Int, Int, Int?)?
            guard let item = self.propose(goal, origin: origin, clock: clock, preview: { point = ($0,$1,$2) }),
                  let (x,y,lines) = point else { return false }
            present(item, x, y, lines)
            return true
        }
        replaceOnce = offer
        if !offer() { revoke() }
    }

    private func propose(_ goal: String, origin: TimeInterval, clock: @escaping () -> TimeInterval,
                         preview: (Int, Int, Int?) -> Void) -> ProposalReview? {
        let board = BoardTask(clock: clock)
        let image = VisualFixture(source: board.boardID, time: origin, mirrored: !redLeft)
        let item = ProposalReview(goal: goal, frame: image, board: board, clock: clock,
                                  attached: { [self] in valid(clock()) }, preview: preview)
        pending = item
        return item
    }
}
