import Foundation
import SwiftUI
import SkyAgentModels

private struct SessionInput: CredentialSource {
    let value: String
    func read() -> String { value }
}

@MainActor
public final class DesktopSession: ObservableObject {
    enum Phase: Equatable {
        case idle, running, cancelling, cancelled, mockPassed, described, correct, mismatch, failed(ModelError)
        var label: String {
            switch self {
            case .idle: return "待命"
            case .running: return "正在测试…"
            case .cancelling: return "正在取消…"
            case .cancelled: return "已取消，已发送的请求可能计费"
            case .mockPassed: return "离线模拟通过 · 未联网"
            case .described: return "已解析窗口原图"
            case .correct: return "合成图验证通过"
            case .mismatch: return "返回颜色与合成图不符"
            case .failed(.timeout): return "请求超时，未重试"
            case .failed(.authentication): return "认证失败"
            case .failed(.rateLimited): return "服务限流，未重试"
            case .failed(.budget): return "已达预算限制"
            case .failed(.missingCredential): return "请输入有效的临时凭证"
            case .failed(let code): return "测试停止 · \(code)"
            }
        }
    }

    @Published private(set) var selected: SelectedFrame?
    @Published private(set) var requiresFrame = false
    @Published private(set) var preparing = false
    @Published private(set) var confirmed: UUID?
    @Published private(set) var caption = ""
    private var preparation: Task<SelectedFrame, Error>?
    private var generation = UUID()
    private var verifiedSynthetic: @MainActor (Date) -> Void = { _ in }
    private var verifyWindow: @MainActor () async -> Bool = { false }
    private var stillValid: @MainActor () -> Bool = { false }

    /// Aggregate readiness only. No access to the frame, OCR or credential.
    public var frameCheckStatus: String {
        preparing ? "preparing" : (selected == nil ? "empty" : "prepared")
    }
    public var hasFrozenWindow: Bool { requiresFrame && selected != nil && stillValid() }

    public convenience init() {
        self.init(timeout: 25_000)
    }

    public func resetSource(capturing: Bool) {
        generation = UUID()
        preparation?.cancel()
        confirmed = nil
        caption = ""
        setEnabled(false)
        selected = nil
        stillValid = { false }
        verifiedSynthetic = { _ in }
        verifyWindow = { false }
        requiresFrame = capturing
        if !busy { phase = .idle }
        if reserved && capturing { summary = "云端名额已使用 · 来源已更改" }
    }

    public func freeze(_ image: CGImage, at time: Date, source: String, synthetic: Bool,
                       onSyntheticMatch: @escaping @MainActor (Date) -> Void = { _ in },
                       verify: @escaping @MainActor () async -> Bool,
                       valid: @escaping @MainActor () -> Bool) {
        resetSource(capturing: true)
        guard !busy, preparation == nil, valid() else { phase = .failed(.forbidden); return }
        stillValid = valid
        verifiedSynthetic = onSyntheticMatch
        verifyWindow = verify
        let ticket = generation
        preparing = true
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try SelectedFrame(image: image, timestamp: time, source: source, synthetic: synthetic)
        }
        preparation = worker
        Task {
            let frame = try? await worker.value
            preparation = nil
            preparing = false
            guard generation == ticket else { return }
            guard valid(), let frame = frame else { phase = .failed(.forbidden); return }
            selected = frame
        }
    }

    func confirm(_ id: UUID, value: Bool) {
        guard enabled, allowed, selected?.id == id, !busy else { return }
        confirmed = value ? id : nil
        if !value { credential = "" }
    }

    var allowed: Bool { !requiresFrame || (selected?.cloudSizeOK == true && stillValid()) }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var enabled = false
    @Published private(set) var reserved = false
    @Published private(set) var summary = "尚无云端用量"
    @Published var credential = ""
    private var job: Task<Void, Never>?
    private let makeTransport: (CredentialSource) throws -> FlashTransport
    private let timeout: Int
    private let budget: Double
    init(timeout: Int = 25_000, budget: Double = 0.0004,
         makeTransport: @escaping (CredentialSource) throws -> FlashTransport = { try Official(source: $0) }) {
        self.timeout = timeout
        self.budget = budget
        self.makeTransport = makeTransport
    }

    var busy: Bool { phase == .running || phase == .cancelling }
    var canSend: Bool { (!requiresFrame || confirmed == selected?.id) && allowed && enabled && !reserved && !busy && !credential.isEmpty }

    func setEnabled(_ value: Bool) {
        enabled = value && !reserved && allowed
        if !enabled {
            confirmed = nil
            credential = ""
            cancel()
        }
    }

    func cancel() {
        guard let job = job else { return }
        phase = .cancelling
        job.cancel()
    }

    func run(cloud: Bool) {
        guard !busy, cloud ? canSend : (!enabled && !requiresFrame) else { return }
        let provider: Flash?
        if cloud {
            defer { credential = "" }
            guard credential.utf8.count <= 512, credential.utf8.allSatisfy({ (33...126).contains($0) }) else {
                phase = .failed(.missingCredential)
                return
            }
            do {
                let transport = try makeTransport(SessionInput(value: credential))
                provider = Flash(transport: transport, consent: .image, budgetUSD: budget, sample: selected)
            } catch {
                phase = .failed(.transport)
                return
            }
            reserved = true
            summary = "已预留 1 次 · 等待用量"
        } else {
            provider = nil
        }
        let grant = selected?.id
        let router: ModelRouter
        if let provider = provider {
            router = ModelRouter(provider: provider, cloudEnabled: true, cloudFixture: .image, windowGrant: grant,
                                 budget: 1, timeoutMS: timeout, retries: 0)
        } else {
            router = ModelRouter(budget: 1, retries: 0)
        }
        phase = .running
        let ticket = generation
        job = Task {
            guard ticket == generation, allowed, !Task.isCancelled else {
                phase = .cancelled
                job = nil
                enabled = false
                return
            }
            if grant != nil {
                let verified = await verifyWindow()
                guard verified, ticket == generation, allowed, !Task.isCancelled, confirmed == grant else {
                    phase = .cancelled
                    summary = "窗口授权已失效，未发送"
                    selected = nil
                    enabled = false
                    confirmed = nil
                    job = nil
                    return
                }
            }
            let start = DispatchTime.now().uptimeNanoseconds
            let final: Phase
            do {
                let answer = try await router.run(ModelRequest(context: .image, scope: grant.map(Scope.confirmedWindow) ?? .syntheticOnly))
                if grant != nil && selected?.redFirst == nil {
                    final = .described
                } else {
                    final = cloud ? (answer.confidence == 1 ? .correct : .mismatch) : .mockPassed
                }
            } catch {
                final = .failed(error as? ModelError ?? .transport)
            }
            if let provider = provider {
                let calls = await provider.calls
                let elapsed = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                var report = "云端尝试 \(calls) 次 · \(elapsed) ms"
                if let usage = await provider.usage, let cost = await provider.estimateUSD {
                    report += "\n输入 \(usage.prompt_tokens) · 输出 \(usage.completion_tokens) · 共 \(usage.total_tokens) tokens"
                    report += String(format: " · 峰时估算 $%.7f", cost)
                } else {
                    report += " · 未收到可核算用量"
                }
                let description = await provider.caption
                if ticket == generation && allowed {
                    summary = report
                    if !Task.isCancelled, final == .described { caption = description ?? "" }
                }
                confirmed = nil
                enabled = false
            }
            phase = ticket != generation || !allowed || Task.isCancelled ? .cancelled : final
            if phase == .correct, cloud, let frame = selected, grant == frame.id, frame.redFirst != nil,
               (0...120).contains(Date().timeIntervalSince(frame.timestamp)) {
                verifiedSynthetic(frame.timestamp)
            }
            job = nil
        }
    }
}

@MainActor
public struct ModelButton: View {
    @ObservedObject private var session: DesktopSession
    private let prepare: @MainActor () -> Void
    private let capturing: Bool
    @State private var presented = false
    public init(session: DesktopSession, capturing: Bool, prepare: @escaping @MainActor () -> Void) {
        self.session = session
        self.prepare = prepare
        self.capturing = capturing
    }
    public var body: some View {
        Button(capturing ? "选帧预览" : "模型测试") { prepare(); presented = true }
            .sheet(isPresented: $presented) {
                ModelPanel(session: session)
                    .onDisappear { session.resetSource(capturing: session.requiresFrame) }
            }
    }
}

struct FrozenPreview: View {
    let image: CGImage
    var body: some View {
        Image(decorative: image, scale: 1).resizable().scaledToFit()
            .frame(width: 490, height: 150)
    }
}

@MainActor
struct ModelPanel: View {
    @ObservedObject var session: DesktopSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(session.requiresFrame ? "窗口原图解析" : "模型测试").font(.title2.bold())
                Spacer()
                Button("关闭") { session.setEnabled(false); dismiss() }
            }
            if let sample = session.selected, let preview = sample.preview {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: sample.source).lineLimit(2)
                    FrozenPreview(image: preview)
                    VStack(alignment: .leading) {
                        Text("本地原图 · 已冻结 · \(preview.width) × \(preview.height) · 无遮罩")
                        Text(sample.timestamp.formatted(date: .omitted, time: .standard))
                        Text("本地 OCR · \(sample.localRegions.count) 个区域").font(.caption)
                        if !sample.localRegions.isEmpty {
                            ScrollView {
                                Text(verbatim: sample.localRegions.map { $0.text }.joined(separator: " · "))
                            }.frame(height: 42)
                        }
                        if !sample.cloudSizeOK { Text("超出单帧预算限制，仅限本地解析") }
                    }
                }
            } else if session.requiresFrame {
                Text(session.preparing ? "本地原图解析中…" : "窗口帧不可用，禁止发送。")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(session.requiresFrame ? "启用 DeepSeek Flash 云端原图解析" : "启用 DeepSeek Flash 云端合成图测试", isOn: Binding(
                        get: { session.enabled }, set: { session.setEnabled($0) }))
                        .disabled(!session.allowed || (!session.enabled && (session.reserved || session.busy)))
                    Text(session.requiresFrame ? "发送范围为完整原图（含可见文字）和固定提示。M2 本地遮罩不适用。" : "仅发送内置 128 × 64 红蓝图和固定提示。")
                    if session.enabled && !session.reserved {
                        if let sample = session.selected {
                            Toggle("确认仅将此窗口当前预览的无遮挡原图发送给 DeepSeek 一次", isOn: Binding(
                                get: { session.confirmed == sample.id },
                                set: { session.confirm(sample.id, value: $0) }))
                        }
                        HStack {
                            SecureField("临时凭证，仅本次使用", text: $session.credential)
                            Button("清除") { session.credential = "" }
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("本次启动剩余云端名额 \(session.reserved ? 0 : 1) / 1 · 超时 25 秒 · 不重试")
                        Text("预估预算 $0.0004 · 最多输出 48 tokens · 实际费用以服务商为准")
                        Text(session.summary).monospacedDigit()
                    }.foregroundStyle(.secondary)
                    Divider()
                    if !session.caption.isEmpty {
                        Text(verbatim: "模型摘要 · " + session.caption)
                    } else {
                        Text(session.phase.label + (session.phase == .correct ? (session.selected?.redFirst == false ? " · 左蓝右红" : " · 左红右蓝") : "")).font(.headline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: session.requiresFrame ? 170 : 245)
            HStack {
                Button("离线模拟") { session.run(cloud: false) }
                    .disabled(session.enabled || session.busy || session.requiresFrame)
                Spacer()
                Button("取消请求") { session.cancel() }.disabled(session.phase != .running)
                Button(session.requiresFrame ? "发送原图（计费）" : "发送合成图（计费）") { session.run(cloud: true) }
                    .buttonStyle(.borderedProminent).disabled(!session.canSend)
            }
        }.padding(20).frame(width: 550).fixedSize(horizontal: false, vertical: true)
    }
}
