import AppKit
import SkyAgentActions
import SkyAgentCapture
import SkyAgentCore

private enum AlignmentFailure: Error { case child, identity, frame, marker, stale, cleanup }

private struct Placement: Equatable {
    let phase: Int
    let window: Int
    let rect: CGRect
    let scale: CGFloat
    let ownsCenter: Bool

    func accepts(_ captured: Placement, stamp: Date, active: Bool) -> Bool {
        active && self == captured && ownsCenter && (0...2).contains(Date().timeIntervalSince(stamp))
    }
}

private func measure(_ image: CGImage, _ p: Placement) throws -> CGFloat {
    let w = image.width, h = image.height
    guard w == 640, h == 360, let context = CGContext(data: nil, width: w, height: h,
        bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw AlignmentFailure.frame }
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
    let rect = p.rect
    let factor = CGFloat(w) / rect.width
    let points = [CGPoint(x: 40, y: 40), CGPoint(x: rect.width-40, y: 40),
                  CGPoint(x: 40, y: rect.height-40), CGPoint(x: rect.width-40, y: rect.height-40),
                  CGPoint(x: rect.width/2, y: rect.height/2), CGPoint(x: 88+p.phase*32, y: 78)]
    var worst: CGFloat = 0
    for (index, point) in points.enumerated() {
        let cx = Int(point.x * factor), cy = Int((rect.height - point.y) * factor)
        var sum = CGPoint.zero, count = 0
        for y in (cy-14)...(cy+14) {
            for x in (cx-14)...(cx+14) {
                let i = (y*w+x)*4
                let red = bytes[i], green = bytes[i+1]
                guard index == 5 ? red > 170 && green < 100 : green > 170 && green > red && bytes[i+2] < 150 else { continue }
                guard let hit = ProbeMapping.pixelCenter(x: x, y: y, pixels: CGSize(width: w, height: h),
                                                         rect: rect) else { throw AlignmentFailure.frame }
                sum.x += hit.x
                sum.y += hit.y
                count += 1
            }
        }
        guard count >= 100 else { throw AlignmentFailure.marker }
        let dx = abs(sum.x / CGFloat(count) - rect.minX - point.x)
        let dy = abs(sum.y / CGFloat(count) - rect.minY - point.y)
        worst = max(worst, max(dx,dy) * factor)
    }
    guard worst <= 1 else { throw AlignmentFailure.marker }
    return worst
}

@MainActor func alignment() async -> Never {
    let child = Process(), request = Pipe(), response = Pipe()
    let capture = MacScreenCapture()
    let fd = response.fileHandleForReading.fileDescriptor
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    child.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("Markers")
    child.standardInput = request
    child.standardOutput = response
    func place(_ phase: Int) async throws -> Placement {
        guard child.isRunning else { throw AlignmentFailure.child }
        try request.fileHandleForWriting.write(contentsOf: Data([UInt8(phase)]))
        var data = [UInt8]()
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 50_000_000)
            var byte: UInt8 = 0
            while data.count < 128 && read(fd, &byte, 1) == 1 {
                if byte == 10 {
                    let fields = String(decoding: data, as: UTF8.self).split(separator: " ").compactMap { Double($0) }
                    guard fields.count == 8, fields[0] == Double(phase), fields[1] > 0,
                          fields[4] == (phase < 3 ? 640 : 800), fields[5] == (phase < 3 ? 360 : 450),
                          fields[6] == 2, fields[7] == (phase == 4 ? 0 : 1) else { throw AlignmentFailure.frame }
                    return Placement(phase: phase, window: Int(fields[1]),
                        rect: CGRect(x: fields[2], y: fields[3], width: fields[4], height: fields[5]), scale: fields[6], ownsCenter: fields[7] == 1)
                }
                data.append(byte)
            }
            if !child.isRunning { break }
        }
        throw AlignmentFailure.child
    }
    var result: Int32 = 1
    do {
        try child.run()
        var previous: Placement?
        var priorStamp: Date?
        for phase in 1...5 {
            let p = try await place(phase)
            if let old = previous {
                guard let stamp = priorStamp, p.window == old.window, !p.accepts(old, stamp: stamp, active: true),
                      phase != 2 || p.rect.origin != old.rect.origin else { throw AlignmentFailure.stale }
            }
            let id = "window:\(child.processIdentifier):\(p.window)"
            guard child.isRunning, let source = try await capture.sources().first(where: { $0.id == id }),
                  child.isRunning else { throw AlignmentFailure.identity }
            try await capture.start(configuration: CaptureConfiguration(framesPerSecond: 15, maximumWidth: 640), source: source)
            for _ in 0..<60 where capture.metrics().receivedFrames == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
            guard child.isRunning, let frame = capture.takeLatestFrame() else { throw AlignmentFailure.frame }
            let error = try measure(frame.image, p)
            guard p.accepts(p, stamp: frame.capturedAt, active: true) == (phase != 4),
                  !p.accepts(p, stamp: Date(timeIntervalSinceNow: -3), active: true) else { throw AlignmentFailure.stale }
            if phase == 5 {
                try await Task.sleep(nanoseconds: 2_100_000_000)
                guard !p.accepts(p, stamp: frame.capturedAt, active: true) else { throw AlignmentFailure.stale }
                print("PASS retained frame expired")
            }
            try await capture.stop()
            let frozen = capture.metrics().receivedFrames
            try await Task.sleep(nanoseconds: 150_000_000)
            guard capture.takeLatestFrame() == nil, capture.metrics().receivedFrames == frozen,
                  !p.accepts(p, stamp: frame.capturedAt, active: false) else { throw AlignmentFailure.cleanup }
            print("PASS phase", phase, "2x, six markers, max axis error px", error)
            previous = p
            priorStamp = frame.capturedAt
        }
        result = 0
    } catch {
        print("FAIL alignment", (error as? AlignmentFailure).map { String(describing: $0) } ?? "capture or helper")
        do { try await capture.stop() } catch { print("FAIL cleanup") }
    }
    request.fileHandleForWriting.closeFile()
    for _ in 0..<20 where child.isRunning { try? await Task.sleep(nanoseconds: 50_000_000) }
    if child.isRunning { child.terminate(); result = 1 }
    if child.processIdentifier > 0 { child.waitUntilExit(); if child.terminationStatus != 0 { result = 1 } }
    exit(result)
}
