// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "lid-awake-guard", targets: ["LidAwakeGuard"]),
    ],
    targets: [
        .target(name: "LidAwakeCore"),
        .executableTarget(name: "LidAwakeGuard", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeGuardTests", dependencies: ["LidAwakeGuard", "LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
