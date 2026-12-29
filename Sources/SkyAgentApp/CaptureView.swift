import SkyAgentFlashKit
import SkyAgentActions
import SkyAgentSessionKit
import SwiftUI
import SkyAgentCapture
import SkyAgentCore

@MainActor
struct CaptureView: View {
    @ObservedObject var model: CaptureViewModel

    @State private var clock = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Label(status, systemImage: statusIcon)
                    .foregroundStyle(statusColor)
                Spacer()
                OfflineTaskButton(feed: { [weak model] in model?.taskReading() },
                                  claim: { [weak model] in model?.claimSyntheticMatch() })
                DesktopActionButton()
                Button("专用合成采集") { model.startSynthetic() }
                    .disabled(!model.canConfigure)
                    .help("仅使用已授权的 SkyAgent Synthetic")
                ModelButton(session: model.testing, capturing: model.canStop, prepare: model.prepareFrame)
                    .disabled(!(model.canConfigure || (model.canStop && model.selectedID.hasPrefix("window:"))))
                Button("停止采集") { model.stop() }
                    .disabled(!model.canStop)
                Button("开始采集") { model.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
            }

            HStack {
                Button(model.refreshing ? "正在刷新…" : "刷新来源") { model.refresh() }
                    .disabled(!model.canConfigure)
                Picker("采集来源", selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
                    Text("请选择显示器或窗口").tag("")
                    ForEach(model.sources) { source in
                        Text(source.name).tag(source.id)
                    }
                }
                .disabled(model.sources.isEmpty || !(model.canConfigure || model.canStop))
            }
            HStack {
                Picker("目标 FPS", selection: $model.fps) {
                    ForEach([5, 10, 15, 30], id: \.self) { rate in Text(String(rate)).tag(rate) }
                }.pickerStyle(.segmented)
                Picker("最大宽度", selection: $model.maximumWidth) {
                    ForEach([640, 960, 1280, 1920, 2560, 3840], id: \.self) { width in
                        Text("\(String(width)) px").tag(width)
                    }
                }.frame(width: 190)
            }.disabled(!model.canConfigure)

            HStack {
                Picker("本地 OCR", selection: $model.ocrRate) {
                    Text("关闭").tag(0)
                    ForEach([1, 2, 5, 10], id: \.self) { rate in Text("\(rate) Hz").tag(rate) }
                }.pickerStyle(.segmented)
                Picker("感知遮罩", selection: $model.maskTop) {
                    Text("下半屏").tag(false)
                    Text("上半屏").tag(true)
                }.frame(width: 180)
            }.disabled(!model.canConfigure)

            if model.ocrRate > 0 {
                let info = model.perception
                HStack {
                    Text(String(format: "OCR %.1f FPS · %.0f ms", info.fps, info.observation?.latencyMS ?? 0))
                    Text("文字区域 \(info.observation?.elements.count ?? 0) · 变化块 \(info.observation?.changedRegions.count ?? 0) · 覆盖 \(info.replaced) · 失败 \(info.failures)")
                }.font(.caption).monospacedDigit()
                Text("遮罩仅用于感知，本地预览仍显示原画面。").font(.caption)
            }
            preview
            if case let .failed(message) = model.state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) {
                    metricValues
                    Spacer(minLength: 4)
                    timestamp
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 18) { metricValues }
                    timestamp
                }
            }
            .font(.callout)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Text("帧到预览")
                if model.frame != nil || model.latency.p95 > 0 {
                    Text(String(format: "P50 %.1f ms    P95 %.1f ms", model.latency.p50, model.latency.p95))
                } else {
                    Text("等待样本")
                }
                Spacer()
            }.font(.callout).monospacedDigit()

                Group {
                Divider()
                Label("刷新来源后选择并开始。切换来源会停止采集，需重新开始。画面仅本地预览，不保存、不上传。", systemImage: "lock.shield")
                    .font(.footnote)
                .foregroundStyle(.secondary)
        }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(minWidth: 680, minHeight: 550)
        .background {
            if model.state == .running {
                Color.clear.onReceive(clock) { _ in model.poll() }
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.9))
            if let frame = model.frame {
                Image(decorative: frame.image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("所选来源实时预览")
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "display")
                        .font(.system(size: 34, weight: .light))
                        .accessibilityHidden(true)
                    Text(previewPlaceholder)
                        .font(.callout)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var metricValues: some View {
        Text("FPS \(model.metrics.framesPerSecond, format: .number.precision(.fractionLength(1)))")
        Text("接收 \(model.metrics.receivedFrames)")
        Text("覆盖 \(model.metrics.overwrites)")
        Text("转换失败 \(model.metrics.conversionFailures)")
        if model.metrics.width > 0, model.metrics.height > 0 {
            Text("\(model.metrics.width) × \(model.metrics.height)")
                .accessibilityLabel("分辨率 \(model.metrics.width) 乘 \(model.metrics.height)")
        }
    }

    private var timestamp: some View {
        Group {
            if let frame = model.frame {
                Text("最新帧 \(frame.capturedAt, format: .dateTime.hour().minute().second())")
            } else {
                Text("尚无预览帧")
            }
        }
        .foregroundStyle(.secondary)
    }

    private var previewPlaceholder: String {
        switch model.state {
        case .idle: return "刷新来源，选择显示器或窗口后开始采集"
        case .starting: return "正在连接屏幕采集"
        case .running: return "正在等待第一帧"
        case .stopping: return "正在结束采集"
        case .failed: return "采集已中断"
        }
    }

    private var status: String {
        switch model.state {
        case .idle: return "未采集"
        case .starting: return "启动中"
        case .running: return "采集中"
        case .stopping: return "停止中"
        case .failed: return "采集失败"
        }
    }

    private var statusIcon: String {
        switch model.state {
        case .idle: return "circle"
        case .starting, .stopping: return "hourglass"
        case .running: return "record.circle"
        case .failed: return "exclamationmark.circle"
        }
    }

    private var statusColor: Color {
        switch model.state {
        case .idle: return .secondary
        case .starting, .stopping: return .orange
        case .running: return .green
        case .failed: return .red
        }
    }
}
