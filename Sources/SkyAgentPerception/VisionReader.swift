import Foundation
import Vision

/// Each read owns its request. Cancellation never calls Vision with the lock held.
final class VisionReader {
    private let lock = NSLock()
    private var closed = false
    private var pending: [UUID: VNRecognizeTextRequest] = [:]

    func cancel() {
        lock.lock()
        closed = true
        let requests = Array(pending.values)
        pending.removeAll()
        lock.unlock()
        for request in requests { request.cancel() }
    }

    func read(_ image: CGImage) throws -> [TextRegion] {
        let id = UUID()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.usesLanguageCorrection = true
        lock.lock()
        guard !closed else { lock.unlock(); throw CancellationError() }
        pending[id] = request
        lock.unlock()

        let result = Result<[TextRegion], Error> {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            return (request.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let box = observation.boundingBox
                let bounds = CGRect(x: box.minX, y: 1 - box.maxY,
                                    width: box.width, height: box.height)
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard !bounds.isEmpty else { return nil }
                return TextRegion(text: candidate.string, bounds: bounds, confidence: candidate.confidence)
            }
        }
        lock.lock()
        let cancelled = pending.removeValue(forKey: id) == nil
        lock.unlock()
        guard !cancelled else { throw CancellationError() }
        return try result.get()
    }

    /// Only the selected-window pipeline supplies previously filtered labels
    /// and the already masked image. Limit this extra work to two small crops.
    func refine(_ items: [TextRegion], in safe: CGImage) throws -> [TextRegion] {
        let width = CGFloat(safe.width), height = CGFloat(safe.height)
        var output = items
        var budget = 2
        for (index, item) in items.enumerated() where budget > 0 {
            let box = item.bounds
            guard (0.5..<0.75).contains(item.confidence), item.text.utf8.count <= 96,
                  box.width >= 0.02, box.height >= 0.02, box.width <= 0.6, box.height <= 0.4,
                  !items.indices.contains(where: { $0 != index && items[$0].bounds.intersects(box) })
            else { continue }
            let pixels = CGRect(x: box.minX * width, y: box.minY * height,
                                width: box.width * width, height: box.height * height)
            let pad = pixels.height * 0.6
            let area = pixels.insetBy(dx: -pad, dy: -pad).integral
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard area.width <= 1024, area.height <= 512, let crop = safe.cropping(to: area) else { continue }
            budget -= 1
            let results = try read(crop)
            guard results.count == 1, let match = results.first, match.text == item.text,
                  (0.75...1).contains(match.confidence) else { continue }
            let rect = CGRect(x: area.minX + match.bounds.minX * area.width,
                              y: area.minY + match.bounds.minY * area.height,
                              width: match.bounds.width * area.width, height: match.bounds.height * area.height)
            let overlap = rect.intersection(pixels)
            guard !overlap.isNull, overlap.width * overlap.height >= 0.8 * max(
                rect.width * rect.height, pixels.width * pixels.height) else { continue }
            // Keep the exact filtered geometry. The second reading supplies
            // confidence only and cannot add a label or move its click point.
            output[index] = TextRegion(text: item.text, bounds: box, confidence: match.confidence)
        }
        return output
    }
}
