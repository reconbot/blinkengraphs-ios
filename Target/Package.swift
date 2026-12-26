// swift-tools-version:6.0
import PackageDescription

// No UI and no sockets, so its tests run on Linux too (ADR 0035).
let package = Package(
    name: "Target",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [.library(name: "Target", targets: ["Target"])],
    dependencies: [
        // Keep in step with project.yml's BlinkengraphsKit version.
        .package(url: "https://github.com/reconbot/blinkengraphs-kit", revision: "99a88d754ffdf03d714dd4caef98cf6a1c87c4d4")
    ],
    targets: [
        .target(name: "Target", dependencies: [.product(name: "BlinkengraphsCore", package: "blinkengraphs-kit")]),
        .testTarget(name: "TargetTests", dependencies: ["Target"]),
    ]
)
