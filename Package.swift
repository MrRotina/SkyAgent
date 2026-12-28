// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkyAgent",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SkyAgent", targets: ["SkyAgentApp"]),
               .executable(name: "SkyAgentMock", targets: ["SkyAgentMock"]),
               .executable(name: "SkyAgentLocal", targets: ["SkyAgentLocal"])],
    targets: [
        .target(name: "SkyAgentCore"),
        .target(name: "SkyAgentModels"),
        .executableTarget(name: "SkyAgentLocal", dependencies: ["SkyAgentModels"]),
        .executableTarget(name: "SkyAgentMock", dependencies: ["SkyAgentModels"]),
        .target(name: "SkyAgentCapture", dependencies: ["SkyAgentCore"]),
        .target(name: "SkyAgentPerception"),
        .executableTarget(name: "SkyAgentApp", dependencies: ["SkyAgentCore", "SkyAgentCapture", "SkyAgentPerception"]),
        .testTarget(name: "SkyAgentCoreTests", dependencies: ["SkyAgentCore"])
    ]
)
