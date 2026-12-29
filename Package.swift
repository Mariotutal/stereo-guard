// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZoneVibeMicGuard",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "micguard", targets: ["MicGuard"])],
    targets: [
        .target(name: "MicGuardCore"),
        .executableTarget(name: "MicGuard", dependencies: ["MicGuardCore"]),
        .testTarget(name: "MicGuardCoreTests", dependencies: ["MicGuardCore"]),
    ],
    swiftLanguageModes: [.v5]
)
