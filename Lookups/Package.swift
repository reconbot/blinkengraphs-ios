// swift-tools-version:6.0
import PackageDescription

// What a domain's records and a host's services mean. No UI and no sockets, so its tests run on Linux too.
let package = Package(
    name: "Lookups",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [.library(name: "Lookups", targets: ["Lookups"])],
    targets: [
        .target(name: "Lookups", resources: [.copy("Resources/built-with.txt"), .copy("Resources/recog.json"), .copy("Resources/recog-license.txt"), .copy("Resources/mark-roots.pem")]),
        .testTarget(name: "LookupsTests", dependencies: ["Lookups"], resources: [.copy("RFC7208"), .copy("BIMI"), .copy("Resources/recog-examples.json")]),
    ]
)
