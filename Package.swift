// swift-tools-version: 6.2
import PackageDescription

let concurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "HexOverlay",
    platforms: [.macOS(.v26)],
    targets: [
        // Transcript parsing, question detection, prompts and the ACP client. Foundation only, so it tests without AppKit.
        .target(name: "HexOverlayCore", swiftSettings: concurrency),
        .executableTarget(
            name: "HexOverlay",
            dependencies: ["HexOverlayCore"],
            swiftSettings: concurrency + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "HexOverlayCoreTests", dependencies: ["HexOverlayCore"], swiftSettings: concurrency),
    ]
)
