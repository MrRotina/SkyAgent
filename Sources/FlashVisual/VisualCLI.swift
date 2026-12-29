import Darwin
import Foundation
import SkyAgentModels

private struct Secret: CredentialSource {
    let value: String
    func read() -> String { value }
}

private struct Rehearsal: FlashTransport {
    let ticket: UUID
    func post(_ payload: Data) async throws -> Data {
        let text = #"{"ticket":"\#(ticket.uuidString)","actions":[["click",240,80],["scroll",240,80,3],["type","B"],["shiftRight",100]]}"#
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash","choices":[["index":0,"finish_reason":"stop",
                "message":["role":"assistant","content":text]]],
            "usage":["prompt_tokens":400,"completion_tokens":80,"total_tokens":480]])
    }
}

@main @MainActor enum VisualCLI {
    static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        let interactive = args.last == "--review"
        if interactive { args.removeLast() }
        let cloud = args == ["--cloud", "--synthetic-plan"]
        guard cloud || args == ["--offline"] else {
            print("Disabled. Use --offline to rehearse.")
            exit(64)
        }
        let board = BoardTask()
        let transport: FlashTransport?
        if cloud {
            print("One paid DeepSeek Flash request. Generated 320x160 board only. Estimated cap USD 0.0005.")
            fflush(stdout)
            do {
                let source = Secret(value: try Terminal().read())
                guard (1...512).contains(source.value.utf8.count), source.value.utf8.allSatisfy({ (33...126).contains($0) })
                else { throw ModelError.missingCredential }
                transport = try Official(source: source)
            } catch {
                print("Stopped before dispatch. Hidden terminal input required.")
                exit(1)
            }
        } else {
            print("OFFLINE simulated proposal and usage")
            transport = nil
        }
        let start = ProcessInfo.processInfo.systemUptime
        let frame = VisualFixture(source: board.boardID, time: start)
        let input = VisualRequest("visual blue 3 B", frame: frame)!
        let provider = VisualFlash(transport ?? Rehearsal(ticket: input.ticket), input: input)
        var failure: ModelError?
        var staged: ProposalReview?
        do { staged = try await requestReview(provider, input: input, board: board) }
        catch { failure = error as? ModelError ?? .invalidResponse }
        print("attempts=\(await provider.calls) elapsed_ms=\(Int((ProcessInfo.processInfo.systemUptime-start)*1000))")
        if let tokens = await provider.usage, let estimate = await provider.estimate {
            print("prompt=\(tokens.prompt_tokens) completion=\(tokens.completion_tokens) total=\(tokens.total_tokens) peak_estimate_USD=\(estimate)")
        }
        if let failure = failure { print("REJECT \(failure)"); exit(1) }
        print("PASS validated proposal only. Executed=0. Memory board, scroll 3 at click, type B, Shift+Right 100 ms.")
        guard let review = staged else { exit(1) }
        print(review.status)
        guard interactive else { review.stop(); return }
        for step in 1...4 {
            guard let id = review.token else { exit(1) }
            print("Enter \(step) to approve this memory step. Anything else stops.")
            fflush(stdout)
            guard readLine() == String(step), review.confirm(id), review.advance(id) else {
                review.stop()
                print("Stopped, refused or expired.")
                exit(1)
            }
            while review.draining { try? await Task.sleep(nanoseconds: 5_000_000) }
            review.refresh()
            print(review.status)
            guard review.receipts.count == step && review.released else { review.stop(); exit(1) }
            if step < 4 { try? await Task.sleep(nanoseconds: 510_000_000) }
        }
        print("PASS reviewed memory receipts 4/4")
    }
}
