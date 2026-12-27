// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SquatCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "SquatCore", path: "Core"),
        .testTarget(name: "SquatCoreTests", dependencies: ["SquatCore"], path: "Tests")
    ]
)
