// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "SkyAgent",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SkyAgent", targets: ["SkyAgentApp"])],
    targets: [
        .target(name: "SkyAgentCore"),
        .target(name: "SkyAgentCapture", dependencies: ["SkyAgentCore"]),
        .target(name: "SkyAgentPerception"),
        .executableTarget(name: "SkyAgentApp", dependencies: ["SkyAgentCore", "SkyAgentCapture", "SkyAgentPerception"]),
        .testTarget(name: "SkyAgentCoreTests", dependencies: ["SkyAgentCore"])
    ]
)
