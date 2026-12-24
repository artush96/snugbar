// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZonePad",
    platforms: [.macOS(.v14)],
    targets: [
        // C declarations for Apple's private MultitouchSupport framework. Loaded with dlopen, never linked.
        .target(name: "CMultitouch"),
        // Pure rules: grid, zones, state machine. No AppKit.
        .target(name: "ZonePadCore"),
        .executableTarget(name: "ZonePad", dependencies: ["ZonePadCore", "CMultitouch"]),
        .testTarget(name: "ZonePadCoreTests", dependencies: ["ZonePadCore"]),
        .testTarget(name: "ZonePadTests", dependencies: ["ZonePad", "ZonePadCore", "CMultitouch"]),
    ]
)
