#if canImport(SkyAgentActions)
import SkyAgentActions
#endif
import Foundation
import SkyAgentModels

/// Indexed synthetic raster, top-left origin. No external pixels or arbitrary text.
struct VisualFixture {
    let id = UUID()
    let source: UUID
    let time: TimeInterval
    let pixels: [UInt8]
    init(source: UUID, time: TimeInterval, mirrored: Bool = false) {
        self.source = source
        self.time = time
        var map = [UInt8](repeating: 0, count: 320 * 160)
        for y in 72..<88 {
            for x in 72..<88 {
                map[y * 320 + x] = mirrored ? 2 : 1
                map[y * 320 + x + 160] = mirrored ? 1 : 2
            }
        }
        pixels = map
    }
}

struct VisualRequest {
    let ticket = UUID()
    let task: String
    let frame: VisualFixture
    let color: UInt8
    let lines: Int
    let sample: String

    init?(_ task: String, frame: VisualFixture) {
        let words = task.components(separatedBy: " ")
        guard words.count == 4, words[0] == "visual", ["red","blue"].contains(words[1]),
              let n = Int(words[2]), (1...8).contains(n), String(n) == words[2],
              ["A","B"].contains(words[3]) else { return nil }
        self.task = task
        self.frame = frame
        color = words[1] == "red" ? 1 : 2
        lines = n
        sample = words[3]
    }
}

protocol VisualPlanProvider {
    var location: Location { get }
    func propose(_ request: VisualRequest) throws -> Data
}

struct VisualProposal: Codable {
    struct Command: Codable {
        var op: String
        var x: Int? = nil
        var y: Int? = nil
        var lines: Int? = nil
        var text: String? = nil
        var ms: Int? = nil
    }
    var scope: String
    var ticket, source, frame: UUID
    var commands: [Command]

    func canonical() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

/// A deterministic stand-in for a vision provider. Select the centroid from pixels.
struct RasterPlanner: VisualPlanProvider {
    let location = Location.mock
    static func center(_ frame: VisualFixture, color: UInt8) throws -> (Int, Int) {
        let pixels = frame.pixels
        var sx = 0, sy = 0, count = 0
        for i in pixels.indices where pixels[i] == color {
            sx += i % 320
            sy += i / 320
            count += 1
        }
        guard count > 0 else { throw ModelError.invalidResponse }
        return (sx / count, sy / count)
    }

    func propose(_ request: VisualRequest) throws -> Data {
        let (x, y) = try Self.center(request.frame, color: request.color)
        return try VisualProposal(scope: "memory-v1", ticket: request.ticket,
            source: request.frame.source, frame: request.frame.id, commands: [
                .init(op: "click", x: x, y: y),
                .init(op: "scroll", x: x, y: y, lines: request.lines),
                .init(op: "type", text: request.sample),
                .init(op: "shiftRight", ms: 100)
            ]).canonical()
    }
}

@MainActor enum VisualAdapter {
    // Operator-only local grammar. No provider reply can select this route.
    static func shortGoal(_ task: String, frame: VisualFixture, board: BoardTask,
                          clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                          preview: (Int, Int, Int?) -> Void = { _, _, _ in },
                          current: @escaping () -> UUID?) -> Bool {
        guard task.utf8.count <= 32 else { return false }
        let words = task.components(separatedBy: " ")
        guard words.count >= 3, words[0] == "visual", ["red", "blue"].contains(words[2]) else { return false }
        let lines: Int?
        switch (words[1], words.count) {
        case ("click", 3): lines = nil
        case ("scroll", 4):
            guard let n = Int(words[3]), String(n) == words[3], (1...8).contains(n) else { return false }
            lines = n
        default: return false
        }
        let color: UInt8 = words[2] == "red" ? 1 : 2
        guard let (x, y) = try? RasterPlanner.center(frame, color: color),
              frame.pixels[y * 320 + x] == color else { return false }
        let accepted = board.proposeMarker(board: frame.source, x: x, y: y, scroll: lines) {
            current() == frame.id && (0...10).contains(clock() - frame.time)
        }
        if accepted { preview(x, y, lines) }
        return accepted
    }

    static func stage(_ task: String, frame: VisualFixture, board: BoardTask,
                      provider: VisualPlanProvider, current: @escaping () -> UUID?,
                      clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) -> Bool {
        let valid = { current() == frame.id && (0...10).contains(clock() - frame.time) }
        guard board.phase == .idle, provider.location == .mock, board.boardID == frame.source,
              task.utf8.count <= 32, let request = VisualRequest(task, frame: frame), valid(),
              let data = try? provider.propose(request) else { return false }
        return review(data, request: request, board: board, current: current, clock: clock)
    }

    static func review(_ data: Data, request: VisualRequest, board: BoardTask,
                       current: @escaping () -> UUID?,
                       clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) -> Bool {
        let frame = request.frame
        let valid = { current() == frame.id && (0...10).contains(clock() - frame.time) }
        guard board.phase == .idle, board.boardID == frame.source, valid(), data.count <= 1024,
              let result = try? JSONDecoder().decode(VisualProposal.self, from: data),
              (try? result.canonical()) == data, result.scope == "memory-v1",
              result.ticket == request.ticket, result.source == frame.source, result.frame == frame.id,
              result.commands.count == 4 else { return false }
        let steps = result.commands
        guard let x = steps[0].x, let y = steps[0].y, let ms = steps[3].ms,
              (0..<320).contains(x), (0..<160).contains(y),
              frame.pixels[y * 320 + x] == request.color, (20...500).contains(ms) else { return false }
        // Canonical comparison rejects extra fields, duplicate keys and parameters on the wrong step.
        var expected = result
        expected.commands = [.init(op: "click", x: x, y: y),
                             .init(op: "scroll", x: x, y: y, lines: request.lines),
                             .init(op: "type", text: request.sample),
                             .init(op: "shiftRight", ms: ms)]
        guard (try? expected.canonical()) == data else { return false }
        return board.proposeVisual(board: result.source, x: x, y: y, lines: request.lines,
                                   sample: request.sample, milliseconds: ms, current: valid)
    }
}
