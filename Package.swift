// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Write0",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Write0", targets: ["Write0"]),
        .library(name: "Write0Core", targets: ["Write0Core"]),
    ],
    targets: [
        // Pure, UI-free logic: Markdown rendering, editor syntax scanning,
        // style checks, parts-of-speech tagging and text statistics.
        .target(
            name: "Write0Core",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The SwiftUI + AppKit application.
        .executableTarget(
            name: "Write0",
            dependencies: ["Write0Core"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "Write0CoreTests",
            dependencies: ["Write0Core"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
