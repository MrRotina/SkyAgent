import Foundation
import SwiftUI
import SkyAgentModels

private struct SessionInput: CredentialSource {
    let value: String
    func read() -> String { value }
}

@MainActor
final class DesktopSession: ObservableObject {
    enum Phase: Equatable {
        case idle, running, cancelling, cancelled, mockPassed, correct, mismatch, failed(ModelError)
        var label: String {
            switch self {
            case .idle: return "待命"
            case .running: return "正在测试…"
            case .cancelling: return "正在取消…"
            case .cancelled: return "已取消，已发送的请求可能计费"
            case .mockPassed: return "离线模拟通过 · 未联网"
            case .correct: return "合成图验证通过 · 左红右蓝"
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
    var canSend: Bool { enabled && !reserved && !busy && !credential.isEmpty }

    func setEnabled(_ value: Bool) {
        enabled = value && !reserved
        if !enabled {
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
        guard !busy, cloud ? canSend : !enabled else { return }
        let provider: Flash?
        if cloud {
            defer { credential = "" }
            guard credential.utf8.count <= 512, credential.utf8.allSatisfy({ (33...126).contains($0) }) else {
                phase = .failed(.missingCredential)
                return
            }
            do {
                let transport = try makeTransport(SessionInput(value: credential))
                provider = Flash(transport: transport, consent: .image, budgetUSD: budget)
            } catch {
                phase = .failed(.transport)
                return
            }
            reserved = true
            summary = "已预留 1 次 · 等待用量"
        } else {
            provider = nil
        }
        let router: ModelRouter
        if let provider = provider {
            router = ModelRouter(provider: provider, cloudEnabled: true, cloudFixture: .image,
                                 budget: 1, timeoutMS: timeout, retries: 0)
        } else {
            router = ModelRouter(budget: 1, retries: 0)
        }
        phase = .running
        job = Task {
            let start = DispatchTime.now().uptimeNanoseconds
            let final: Phase
            do {
                let answer = try await router.run(ModelRequest(context: .image))
                final = cloud ? (answer.confidence == 1 ? .correct : .mismatch) : .mockPassed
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
                summary = report
                enabled = false
            }
            phase = Task.isCancelled ? .cancelled : final
            job = nil
        }
    }
}

@MainActor
public struct ModelButton: View {
    @StateObject private var session = DesktopSession()
    @State private var presented = false
    public init() {}
    public var body: some View {
        Button("模型测试") { presented = true }
            .sheet(isPresented: $presented) {
                ModelPanel(session: session)
                    .onDisappear { session.setEnabled(false) }
            }
    }
}

@MainActor
struct ModelPanel: View {
    @ObservedObject var session: DesktopSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("模型测试").font(.title2.bold())
                Spacer()
                Button("关闭") { session.setEnabled(false); dismiss() }
            }
            Toggle("启用 DeepSeek Flash 云端合成图测试", isOn: Binding(
                get: { session.enabled }, set: { session.setEnabled($0) }))
                .disabled(!session.enabled && (session.reserved || session.busy))
            Text("仅发送内置 128 × 64 红蓝图和固定提示。不会读取采集画面、识别文本或文件。")
            if session.enabled && !session.reserved {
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
            Text(session.phase.label).font(.headline)
            HStack {
                Button("离线模拟") { session.run(cloud: false) }
                    .disabled(session.enabled || session.busy)
                Spacer()
                Button("取消请求") { session.cancel() }.disabled(session.phase != .running)
                Button("发送合成图（计费）") { session.run(cloud: true) }
                    .buttonStyle(.borderedProminent).disabled(!session.canSend)
            }
        }.padding(24).frame(width: 550)
    }
}
