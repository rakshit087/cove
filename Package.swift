// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cove",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Cove", targets: ["Cove"]),
        .library(name: "CoveKit", targets: ["CoveKit"]),
    ],
    targets: [
        .target(name: "CoveKit"),
        .executableTarget(name: "Cove", dependencies: ["CoveKit"]),
        .testTarget(name: "CoveKitTests", dependencies: ["CoveKit"]),
        // Runs against a real Docker socket. Set COVE_DOCKER_SOCKET to enable.
        .testTarget(name: "CoveIntegrationTests", dependencies: ["CoveKit"]),
    ],
    swiftLanguageModes: [.v5]
)
