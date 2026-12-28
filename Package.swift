// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HideFromShare",
    defaultLocalization: "en",
    platforms: [.macOS("14.2")],
    products: [.executable(name: "HideFromShare", targets: ["HideFromShare"])],
    targets: [
        .target(name: "HideFromShareCore", resources: [.process("Resources")]),
        .executableTarget(name: "HideFromShare", dependencies: ["HideFromShareCore"]),
        .testTarget(name: "HideFromShareCoreTests", dependencies: ["HideFromShareCore"])
    ]
)
