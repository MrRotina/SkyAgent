import Foundation
import SkyAgentModels

@main enum Local {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count == 2, ["--check", "--local"].contains(args[0]) else {
            print("Disabled. Use --check MODEL or --local MODEL with a trusted offline Ollama service.")
            return
        }
        do {
            let provider = try Ollama(model: args[1], transport: Loopback())
            if args[0] == "--check" {
                try await provider.preflight()
                print("Preflight passed. No inference.")
                return
            }
            let router = ModelRouter(provider: provider, localEnabled: true, budget: 1, timeoutMS: 60000, retries: 0)
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try await router.run(ModelRequest(goal: .detectChange, context: .image))
            let usage = await router.usage()
            print("total_ms=\((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) attempts=\(usage.attempts) verdict=\(result.verdict) confidence=\(result.confidence)")
            guard result.verdict == .changed else { exit(1) }
        } catch ModelError.insufficientMemory {
            print("Stopped before generation: insufficient memory headroom.")
            exit(1)
        } catch let error as ModelError {
            print("Stopped: \(error)")
            exit(1)
        } catch {
            print("Stopped: local transport or decoding failure.")
            exit(1)
        }
    }
}
