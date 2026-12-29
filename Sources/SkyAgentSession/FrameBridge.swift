import Foundation
import CoreGraphics

/// Keep the image and its observation together through latest-only selection.
@MainActor final class FrameBridge {
    struct Frame {
        let id = UUID()
        let image: CGImage
        let reading: SyntheticReading
        let generation: UUID
    }
    private let flow: ObservationFlow
    private var waiting: Frame?
    var generation: UUID { flow.generation }
    init(epoch: UUID) { flow = ObservationFlow(epoch: epoch) }

    func offer(_ frame: Frame) -> Bool {
        guard flow.offer(frame.reading, generation: frame.generation) else { return false }
        waiting = frame
        return true
    }

    func take(approved: UUID) -> (CGImage, ObservationFlow.Sample)? {
        guard let frame = waiting, frame.id == approved, flow.active == nil else { return nil }
        waiting = nil
        guard let sample = flow.take(), sample.timestamp == frame.reading.timestamp,
              sample.epoch == frame.reading.epoch, sample.generation == frame.generation else { return nil }
        return (frame.image, sample)
    }

    func finish(_ sample: ObservationFlow.Sample) -> Bool { flow.finish(sample) }
    func stop() {
        waiting = nil
        flow.stop()
    }
}
