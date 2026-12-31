// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NEXUS",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NEXUS", targets: ["NEXUS"]),
        .library(name: "NexusKit", targets: ["NexusKit"]),
    ],
    targets: [
        // The protocol, the connection to the NEXUS daemon and the app state. No UI, so it is unit-tested.
        .target(name: "NexusKit"),
        // The menu-bar app: chat, agents, memory, approvals, first-run permissions.
        .executableTarget(name: "NEXUS", dependencies: ["NexusKit"]),
        .testTarget(name: "NexusKitTests", dependencies: ["NexusKit"]),
    ]
)
