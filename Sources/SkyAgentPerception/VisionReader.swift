import Foundation
import Vision

/// Each read owns its request. Cancellation never calls Vision with the lock held.
final class VisionReader {
    private let lock = NSLock()
    private var pending: [UUID: VNRecognizeTextRequest] = [:]

    func cancel() {
        lock.lock()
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
}
