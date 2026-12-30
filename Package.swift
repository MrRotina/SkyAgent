// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkyAgent",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SkyAgentSession", targets: ["SkyAgentSession"]),
               .executable(name: "SkyAgentActionLab", targets: ["SkyAgentActionLab"]),
               .executable(name: "SkyAgent", targets: ["SkyAgentApp"]),
               .executable(name: "SkyAgentMock", targets: ["SkyAgentMock"]),
               .executable(name: "SkyAgentFlash", targets: ["SkyAgentFlash"])],
    targets: [
        .target(name: "SkyAgentSessionKit", dependencies: ["SkyAgentActions", "SkyAgentModels", "SkyAgentFlashKit"], path: "Sources/SkyAgentSession"),
        .executableTarget(name: "SkyAgentSession", dependencies: ["SkyAgentSessionKit"], path: "Sources/SessionCLI"),
        .target(name: "SkyAgentActions", path: "Sources/ActionLab"),
        .executableTarget(name: "SkyAgentActionLab", dependencies: ["SkyAgentActions"], path: "Sources/ActionDemo"),
        .target(name: "SkyAgentCore"),
        .target(name: "SkyAgentModels"),
        .target(name: "SkyAgentFlashKit", dependencies: ["SkyAgentModels", "SkyAgentPerception"], path: "Sources/SkyAgentFlash"),
        .executableTarget(name: "SkyAgentFlash", dependencies: ["SkyAgentFlashKit"], path: "Sources/FlashCommand"),
        .executableTarget(name: "SkyAgentMock", dependencies: ["SkyAgentModels"]),
        .target(name: "SkyAgentCapture", dependencies: ["SkyAgentCore"]),
        .target(name: "SkyAgentPerception"),
        .executableTarget(name: "SkyAgentApp", dependencies: ["SkyAgentSessionKit", "SkyAgentActions", "SkyAgentCore", "SkyAgentCapture", "SkyAgentPerception", "SkyAgentFlashKit"]),
        .testTarget(name: "SkyAgentCoreTests", dependencies: ["SkyAgentCore"])
    ]
)
