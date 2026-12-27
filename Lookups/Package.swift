// swift-tools-version:6.0
import PackageDescription

// What a domain's records mean. No UI and no sockets, so its tests run on Linux too.
let package = Package(
    name: "Lookups",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [.library(name: "Lookups", targets: ["Lookups"])],
    targets: [
        .target(name: "Lookups"),
        .testTarget(name: "LookupsTests", dependencies: ["Lookups"], resources: [.copy("RFC7208")]),
    ]
)
