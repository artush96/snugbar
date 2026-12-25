// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Snugbar",
    platforms: [.macOS(.v14)],
    targets: [
        // C declarations for Apple's private MultitouchSupport framework. Loaded with dlopen, never linked.
        .target(name: "CMultitouch"),
        // Pure rules: grid, zones, state machine. No AppKit.
        .target(name: "SnugbarCore"),
        .executableTarget(name: "Snugbar", dependencies: ["SnugbarCore", "CMultitouch"]),
        // Runs with the rights of the system, so it is as small as possible: sleep on or off, nothing else.
        .executableTarget(name: "SnugbarLid", dependencies: ["SnugbarCore"]),
        .testTarget(name: "SnugbarCoreTests", dependencies: ["SnugbarCore"]),
        .testTarget(name: "SnugbarTests", dependencies: ["Snugbar", "SnugbarCore", "CMultitouch"]),
    ]
)
