// swift-tools-version:6.0
import PackageDescription

// No UI and no sockets, so its tests run on Linux too (ADR 0035).
let package = Package(
    name: "Target",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [.library(name: "Target", targets: ["Target"])],
    dependencies: [
        // Keep in step with project.yml's BlinkengraphsKit version.
        .package(url: "https://github.com/reconbot/blinkengraphs-kit", revision: "95fa27f9921f9bb1705cb95fec2971022167fbbd")
    ],
    targets: [
        .target(name: "Target", dependencies: [.product(name: "BlinkengraphsCore", package: "blinkengraphs-kit")]),
        .testTarget(name: "TargetTests", dependencies: ["Target"]),
    ]
)
