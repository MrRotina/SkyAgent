import SwiftUI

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
                Button("停止采集") { model.stop() }
                    .disabled(!model.canStop)
                Button("开始采集") { model.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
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

            Divider()
            Label("仅在你点击开始后采集主显示器。预览仅在本机处理，不保存画面、不上传。", systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(minWidth: 580, minHeight: 420)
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
                    .accessibilityLabel("主显示器实时预览")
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
        Text("丢帧 \(model.metrics.droppedFrames)")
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
        case .idle: return "开始采集后显示主显示器画面"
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
