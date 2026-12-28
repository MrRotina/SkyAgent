import SkyAgentModels

@main
struct Offline {
    static func main() async throws {
        let router = ModelRouter(budget: 3)
        print("OFFLINE MOCK | cloud disabled | simulated units only")
        for fixture in [Fixture.text, .image, .observation] {
            let result = try await router.run(ModelRequest(context: fixture))
            print("\(fixture.capability.rawValue) -> \(result.verdict.rawValue)")
        }
        let usage = await router.usage()
        print("requests=\(usage.requests) attempts=\(usage.attempts) simulated=\(usage.units) remaining=\(usage.remaining)")
        do {
            _ = try await router.run(ModelRequest())
            fatalError("budget guard failed")
        } catch ModelError.budget {
            print("STOP budget exhausted")
        }
    }
}
