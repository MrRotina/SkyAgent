import Foundation
import SkyAgentModels
#if canImport(SkyAgentFlashKit)
import SkyAgentFlashKit
#endif

/// No pixels or free-form text. The full source identity stays in process.
struct AdviceInput {
    let ticket: UUID
    let source: UUID
    let frame: UUID
    let sequence: Int
    let date: Date
    let target: WorkspaceGoal
    let completed: Int
    let centers: [WorkspaceReading.Label: (Int, Int)]

    init?(_ request: LayoutRequest) {
        guard request.supported, !request.program.goals.contains(where: { $0.label.isSlot }) else { return nil }
        ticket = request.ticket
        source = request.reading.source
        frame = request.frame
        sequence = request.reading.sequence
        date = request.reading.timestamp
        target = request.program.goals[request.index]
        completed = request.prior.reduce(0) { $0 + $1.target.actionCount }
        var points = [WorkspaceReading.Label: (Int, Int)]()
        for label in [WorkspaceReading.Label.search, .filter, .details] {
            guard let box = request.reading.target(label) else { continue }
            points[label] = (Int(box.midX * 320), Int(box.midY * 160))
        }
        guard points[target.label] != nil else { return nil }
        centers = points
    }
}

struct AdviceResult {
    let ticket: UUID
    let source: UUID
    let frame: UUID
    let sequence: Int
    let x, y: Int
    let tokens: Int
    let estimatedUSD: Double
}

protocol WorkspaceAdvisor: Sendable {
    func propose(_ input: AdviceInput, credential: String) async throws -> AdviceResult
}

/// Count all grants before dispatch. Never restore a slot on uncertain delivery.
@MainActor final class AdviceAllowance {
    static let shared = AdviceAllowance()
    static let reserve = 0.0005
    private(set) var remaining = 4
    private var lastGrant: TimeInterval?
    var stepReady: Bool {
        guard let last = lastGrant else { return true }
        return ProcessInfo.processInfo.systemUptime - last >= 2
    }
    private var used = Set<UUID>()
    func reserve(_ ticket: UUID) -> Bool {
        guard remaining > 0, used.insert(ticket).inserted else { return false }
        lastGrant = ProcessInfo.processInfo.systemUptime
        remaining -= 1
        return true
    }
}

#if canImport(SkyAgentFlashKit)
protocol FlashStepAdvisor: Sendable {
    func decide(_ query: WorkbenchQuery, credential: String) async throws -> WorkbenchApproval
}

struct OfficialStepAdvisor: FlashStepAdvisor {
    func decide(_ query: WorkbenchQuery, credential: String) async throws -> WorkbenchApproval {
        try await WorkbenchFlash.propose(query, grant: query.ticket, credential: credential)
    }
}

struct FlashLayoutAdvisor: WorkspaceAdvisor {
    func propose(_ input: AdviceInput, credential: String) async throws -> AdviceResult {
        guard let tag = WorkbenchQuery.Tag(rawValue: input.target.label.rawValue) else { throw ModelError.forbidden }
        var layout = [WorkbenchQuery.Tag: (Int,Int)]()
        for (label, point) in input.centers {
            guard let key = WorkbenchQuery.Tag(rawValue: label.rawValue) else { throw ModelError.forbidden }
            layout[key] = point
        }
        let intent: WorkbenchQuery.Intent
        switch input.target.intent {
        case .click: intent = .click
        case .scroll(let n): intent = .scroll(n)
        case .enter("A", let select): intent = .sampleA(select)
        case .enter("B", let select): intent = .sampleB(select)
        default: throw ModelError.forbidden
        }
        let query = try WorkbenchQuery(ticket: input.ticket, layout: layout, target: tag,
                                       intent: intent, completed: input.completed)
        let reply = try await WorkbenchFlash.propose(query, grant: input.ticket, credential: credential)
        try Task.checkCancellation()
        return AdviceResult(ticket: reply.ticket, source: input.source, frame: input.frame,
                            sequence: input.sequence, x: reply.x, y: reply.y, tokens: reply.tokens, estimatedUSD: reply.estimateUSD)
    }
}
#endif
