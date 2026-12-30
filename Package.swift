// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StereoGuard",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "micguard", targets: ["MicGuard"]),
        .executable(name: "StereoGuardMenu", targets: ["StereoGuardApp"]),
    ],
    targets: [
        // Decisions and data. Foundation only, no system state.
        .target(name: "StereoGuardCore"),
        // Core Audio, Bluetooth, launchd, and the enforcement loop.
        .target(name: "StereoGuardSystem", dependencies: ["StereoGuardCore"]),
        .executableTarget(name: "MicGuard", dependencies: ["StereoGuardCore", "StereoGuardSystem"]),
        .executableTarget(name: "StereoGuardApp", dependencies: ["StereoGuardCore", "StereoGuardSystem"]),
        .testTarget(name: "StereoGuardCoreTests", dependencies: ["StereoGuardCore"]),
        .testTarget(name: "StereoGuardSystemTests", dependencies: ["StereoGuardCore", "StereoGuardSystem"]),
    ],
    swiftLanguageModes: [.v5]
)
