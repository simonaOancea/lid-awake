// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LidAwakeCore"),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
