// swift-tools-version:6.0
import PackageDescription

// libFuzzer over everything Lookups/ reads from a stranger (docs/adr/0047). Linux only: Xcode's toolchain has no libFuzzer.
let package = Package(
    name: "Fuzz",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../Lookups")],
    targets: [
        .executableTarget(name: "FuzzLookups", dependencies: ["Lookups"], swiftSettings: [.unsafeFlags(["-parse-as-library"])]),
    ]
)
