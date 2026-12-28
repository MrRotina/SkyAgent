import Foundation
import SkyAgentModels

private struct Once: CredentialSource {
    let value: String
    func read() -> String { value }
}

public enum FlashCLI {
    public static func run() async {
        guard Array(CommandLine.arguments.dropFirst()) == ["--cloud", "--synthetic-image"] else {
            print("Disabled. No request. Requires --cloud --synthetic-image")
            return
        }
        print("One paid deepseek-flash synthetic image request. Peak estimate USD 0.0003648 for 1024 input + 48 output. Empty credential aborts.")
        do {
            let source = Once(value: try Terminal().read())
            guard !source.value.isEmpty else { throw ModelError.missingCredential }
            let flash = Flash(transport: try Official(source: source), consent: .image)
            let router = ModelRouter(provider: flash, cloudEnabled: true, cloudFixture: .image,
                                     budget: 1, timeoutMS: 25000, retries: 0)
            let start = DispatchTime.now().uptimeNanoseconds
            let result: ModelResponse?
            do { result = try await router.run(ModelRequest(context: .image)) }
            catch {
                result = nil
                print("Stopped: \(error as? ModelError ?? .transport)")
            }
            print("attempts=\(await flash.calls) elapsed_ms=\((DispatchTime.now().uptimeNanoseconds - start)/1_000_000)")
            if let usage = await flash.usage, let estimate = await flash.estimateUSD {
                let hit = try usage.validatedHits()
                print("prompt=\(usage.prompt_tokens) completion=\(usage.completion_tokens) total=\(usage.total_tokens) hits=\(hit) peak_estimate_USD=\(estimate)")
            }
            guard let answer = result else { exit(1) }
            guard answer.confidence == 1 else { print("Fixture mismatch"); exit(1) }
            print("PASS left=red right=blue")
        } catch {
            print("Stopped before sending. No usable terminal credential.")
            exit(1)
        }
    }
}
