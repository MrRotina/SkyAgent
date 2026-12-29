import Darwin
import Foundation
import SkyAgentModels

private struct MemoryInput: CredentialSource {
    let value: String
    func read() -> String { value }
}

// Deterministic replies for CLI rehearsal only. PairChecks independently
// decodes the actual PNGs sent through the same coordinator.
private actor Rehearsal: FlashTransport {
    var count = 0
    func post(_ payload: Data) async throws -> Data {
        guard count < 2 else { throw ModelError.budget }
        let answer = count == 0 ? #"{"left":"red","right":"blue"}"# : #"{"left":"blue","right":"red"}"#
        count += 1
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash", "choices":[["index":0,"finish_reason":"stop",
            "message":["role":"assistant","content":answer]]],
            "usage":["prompt_tokens":259,"completion_tokens":9 + count,"total_tokens":268 + count]])
    }
}

@main @MainActor enum PairCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--offline"] {
            print("OFFLINE synthetic responses and simulated usage only")
            await run(Rehearsal())
        } else if args == ["--cloud", "--synthetic-pair", "--approve-red-blue", "--approve-blue-red"] {
            print("DeepSeek Flash: two generated 128x64 PNGs only. Estimated limit USD 0.0008. Ctrl-C stops locally.")
            fflush(stdout)
            do {
                let source = MemoryInput(value: try Terminal().read())
                guard (1...512).contains(source.value.utf8.count),
                      source.value.utf8.allSatisfy({ (33...126).contains($0) }) else {
                    throw ModelError.missingCredential
                }
                let transport = try Official(source: source)
                await run(transport)
            } catch {
                print("Stopped before dispatch. A hidden interactive terminal credential is required.")
                exit(1)
            }
        } else {
            print("Disabled. No request. Use --offline for rehearsal.")
            exit(64)
        }
    }

    static func run<T: FlashTransport>(_ peer: T) async {
        let pair = Pair(peer)
        for index in 0...1 {
            if index == 1 {
                do { try await Task.sleep(nanoseconds: 2_010_000_000) }
                catch { pair.stop(); exit(1) }
            }
            let id = pair.offer(redFirst: index == 0)
            let start = ProcessInfo.processInfo.systemUptime
            guard await pair.send(id), let usage = pair.usage else {
                print("Stopped. Reserved attempts=\(pair.attempts) verified=\(pair.accepted) reason=\(pair.failure ?? .invalidResponse)")
                exit(1)
            }
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            let colors = index == 0 ? "red/blue" : "blue/red"
            print("verified=\(pair.accepted) colors=\(colors) elapsed_ms=\(ms) prompt=\(usage.prompt_tokens) completion=\(usage.completion_tokens) total=\(usage.total_tokens) cumulative_peak_estimate_USD=\(pair.estimate)")
            fflush(stdout)
        }
        pair.stop()
        print("PASS pair 2/2")
    }
}
