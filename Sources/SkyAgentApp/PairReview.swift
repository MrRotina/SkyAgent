import SwiftUI
#if canImport(SkyAgentFlashKit) && !CAPTURE_PAIR_CHECK
import SkyAgentFlashKit
#endif

/// Local diagnostic and offline test drivers only.
@MainActor protocol OfflinePairDriver: AnyObject {
    var readyAt: TimeInterval { get }
    var estimate: Double { get }
    func stage(_ snapshot: SyntheticPairFeed.Snapshot) -> UUID?
    func verify(_ id: UUID) async -> Bool
    func cancel()
}

@MainActor final class PairReview: ObservableObject, Identifiable {
    enum State: Equatable { case idle, review(UUID), pending, waiting, complete, stopped }
    @Published private(set) var state = State.idle
    @Published private(set) var preview: SyntheticPairFeed.Snapshot?
    @Published private(set) var verified = 0
    @Published private(set) var attempts = 0
    @Published private(set) var estimate = 0.0
    @Published private(set) var message = "等待选帧"
    @Published private(set) var remaining = 0.0
    private let feed: SyntheticPairFeed
    private let driver: OfflinePairDriver
    let cloudEnabled = false
    let ceiling = 0.0008
    @Published private(set) var feedback: [String] = []
    var source: String { feed.window }
    var canFreeze: Bool {
        (state == .idle || state == .waiting) && attempts < 2 &&
            ProcessInfo.processInfo.systemUptime >= driver.readyAt
    }

    init(feed: SyntheticPairFeed, driver: OfflinePairDriver) {
        self.feed = feed
        self.driver = driver
        if !feed.bindOnce({ [weak self] in self?.stop("来源已撤销") }) {
            state = .stopped
            message = "此来源已被绑定或撤销"
        }
    }

    func refresh() {
        guard state != .complete, state != .stopped else { return }
        guard feed.current() != nil else { stop("来源已失效"); return }
        if let frame = preview {
            guard frame.fresh else { stop("预览已过期"); return }
            remaining = 2 - max(Date().timeIntervalSince(frame.timestamp),
                                ProcessInfo.processInfo.systemUptime - frame.arrival)
        } else if state == .waiting {
            remaining = max(0, driver.readyAt - ProcessInfo.processInfo.systemUptime)
            message = canFreeze ? "可选取下一帧" : "等待两秒间隔"
        }
    }

    func freeze() {
        guard canFreeze else { return }
        guard let snapshot = feed.current(), let id = driver.stage(snapshot) else {
            stop("来源不可用或帧重复")
            return
        }
        preview = snapshot
        state = .review(id)
        message = "请核对完整原图"
        refresh()
    }

    func confirm(_ id: UUID) async {
        refresh()
        guard state == .review(id), !Task.isCancelled, attempts < 2 else { return }
        attempts += 1
        state = .pending
        message = "正在离线验证"
        let ok = await driver.verify(id)
        guard state == .pending else { return }
        guard ok, !Task.isCancelled, preview?.fresh == true, feed.current() != nil,
              driver.estimate.isFinite, driver.estimate >= estimate,
              driver.estimate <= ceiling else { stop("验证失败或超过预算"); return }
        estimate = driver.estimate
        verified += 1
        if let local = driver as? LocalColorDriver, let result = local.result {
            feedback.append("第\(verified)帧 · " + result)
        }
        preview = nil
        remaining = 0
        state = verified == 2 ? .complete : .waiting
        if state == .complete {
            message = "两帧均已验证"
            driver.cancel()
            feed.revoke()
        } else { refresh() }
    }

    func stop(_ reason: String = "已撤销") {
        guard state != .stopped && state != .complete else { return }
        state = .stopped
        preview = nil
        remaining = 0
        message = reason
        driver.cancel()
        feed.revoke()
    }
}

@MainActor struct PairReviewPanel: View {
    @ObservedObject var model: PairReview
    let stopCapture: @MainActor () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SkyAgent Synthetic · 双帧离线验证").font(.headline)
            Text("云端关闭 · 本地色块校验 · 来源 \(model.source)")
            if let frame = model.preview {
                Image(decorative: frame.image, scale: 1).resizable().scaledToFit()
                    .frame(width: 512, height: 288)
                Text("原图 \(frame.image.width) × \(frame.image.height) · \(frame.timestamp.formatted())")
            } else {
                Text("尚无待确认帧").frame(width: 512, height: 288)
            }
            Text("\(model.message) · 剩余 \(model.remaining, specifier: "%.1f") 秒")
            Text("已验证 \(model.verified)/2 · 尝试 \(model.attempts)/2 · 不联网，不产生云费用")
            if !model.feedback.isEmpty { Text(model.feedback.joined(separator: "   ")) }
            HStack {
                Button("冻结当前帧") { model.freeze() }.disabled(!model.canFreeze)
                if case let .review(id) = model.state {
                    Button("确认本帧") { Task { await model.confirm(id) } }
                }
                Button("撤销") { model.stop() }
                Button("停止采集") { model.stop(); stopCapture() }
                Spacer()
                Button("关闭") { model.stop(); dismiss() }
            }
        }.padding(20)
        .task {
            while !Task.isCancelled && model.state != .stopped && model.state != .complete {
                model.refresh()
                do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            }
        }
        .onDisappear { model.stop() }
    }
}

/// A single retained, immutable preview. Credentials and remote transports are absent.
@MainActor private final class LocalColorDriver: OfflinePairDriver {
    private var pending: (UUID, SyntheticPairFeed.Snapshot)?
    private var last: Date?
    private var cancelled = false
    private(set) var readyAt: TimeInterval = 0
    private(set) var result: String?
    let estimate = 0.0

    func stage(_ snapshot: SyntheticPairFeed.Snapshot) -> UUID? {
        guard !cancelled, pending == nil, snapshot.fresh,
              last.map({ snapshot.timestamp > $0 }) ?? true else { return nil }
        let id = UUID()
        last = snapshot.timestamp
        pending = (id, snapshot)
        return id
    }

    func verify(_ id: UUID) async -> Bool {
        guard !cancelled, let (token, frame) = pending, token == id else { return false }
        pending = nil
        guard frame.fresh, let red = try? SyntheticPatternCheck.redOnLeft(frame.image) else { return false }
        result = red ? "左红右蓝" : "左蓝右红"
        readyAt = ProcessInfo.processInfo.systemUptime + 2
        return true
    }

    func cancel() {
        cancelled = true
        pending = nil
    }
}

@MainActor final class PairPresentation: ObservableObject {
    @Published var sheet: PairReview? {
        willSet { if sheet !== newValue { sheet?.stop() } }
    }
    @Published private(set) var unavailable = false

    func open(diagnostics: Bool, makeFeed: @MainActor () -> SyntheticPairFeed?) {
        close()
        guard diagnostics else { return }
        guard let feed = makeFeed() else { unavailable = true; return }
        sheet = PairReview(feed: feed, driver: LocalColorDriver())
    }

    func close() {
        sheet = nil
        unavailable = false
    }
}
