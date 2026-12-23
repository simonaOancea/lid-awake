// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "lid-awake",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "lid-awake-guard", targets: ["LidAwakeGuard"]),
        .executable(name: "lid-awake", targets: ["LidAwakeApp"]),
    ],
    targets: [
        .target(name: "LidAwakeCore"),
        .executableTarget(name: "LidAwakeGuard", dependencies: ["LidAwakeCore"]),
        .executableTarget(name: "LidAwakeApp", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeCoreTests", dependencies: ["LidAwakeCore"]),
        .testTarget(name: "LidAwakeGuardTests", dependencies: ["LidAwakeGuard", "LidAwakeCore"]),
        .testTarget(name: "LidAwakeAppTests", dependencies: ["LidAwakeApp", "LidAwakeGuard", "LidAwakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
