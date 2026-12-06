// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cove",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Cove", targets: ["Cove"]),
        .library(name: "CoveKit", targets: ["CoveKit"]),
    ],
    dependencies: [
        // In-app updates. Pinned exactly: the bundled framework, its helpers and the appcast tools
        // (generate_keys, generate_appcast) must come from the same release.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "CoveKit"),
        // SwiftPM records the deployment target as the SDK version (14.0), which makes macOS 26
        // draw the app in the old style. Record SDK 26 so the app gets Liquid Glass.
        // The rpath lets the bundled app find Sparkle.framework in Contents/Frameworks (bundle.sh copies it there).
        .executableTarget(name: "Cove", dependencies: ["CoveKit", .product(name: "Sparkle", package: "Sparkle")],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                                         "-Xlinker", "14.0", "-Xlinker", "26.0",
                                                         "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "CoveKitTests", dependencies: ["CoveKit"]),
        // App-level logic (AppModel) against the in-memory mocks.
        .testTarget(name: "CoveAppTests", dependencies: ["Cove", "CoveKit"]),
        // Runs against a real Docker socket. Set COVE_DOCKER_SOCKET to enable.
        .testTarget(name: "CoveIntegrationTests", dependencies: ["CoveKit"]),
    ],
    swiftLanguageModes: [.v5]
)
