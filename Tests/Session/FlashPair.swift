import Foundation

/// Metadata-only contract probe. No Flash transport, images or credentials.
@main @MainActor enum FlashPair {
    static func main() {
        var now = Date()
        let source = UUID()
        let flow = ObservationFlow(epoch: source, clock: { now })
        var pending: (ObservationFlow.Sample, UUID)?
        var attempts = 0
        var next = now
        func reserve(_ frame: UUID, stamp: Date) -> Bool {
            guard attempts < 2, now >= next, pending == nil, flow.waiting?.timestamp == stamp,
                  let sample = flow.take() else { return false }
            pending = (sample, frame)
            attempts += 1
            next = now.addingTimeInterval(2)
            return true
        }
        func accept(_ sample: ObservationFlow.Sample, _ grant: UUID) -> Bool {
            guard pending?.0 == sample, pending?.1 == grant else { return false }
            pending = nil
            return flow.finish(sample)
        }
        func offer() {
            precondition(flow.offer(SyntheticReading(epoch: source, timestamp: now, changes: 2),
                                    generation: flow.generation))
        }
        offer()
        let a = UUID(), b = UUID()
        precondition(!reserve(a, stamp: now.addingTimeInterval(-0.1)))
        precondition(reserve(a, stamp: now))
        let first = pending!.0
        precondition(!accept(first, b) && accept(first, a) && !accept(first, a))
        now.addTimeInterval(1)
        offer()
        precondition(!reserve(b, stamp: now))
        now.addTimeInterval(1)
        offer()
        precondition(reserve(b, stamp: now))
        let second = pending!.0
        precondition(!accept(first, a))
        flow.stop()
        precondition(!accept(second, b) && flow.accepted == 1 && attempts == 2)
        print("PASS metadata pair: mismatched frame/grant, duplicate, early dispatch and post-stop reply rejected")
    }
}
