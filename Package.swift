// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HoldPad",
    platforms: [.macOS(.v14)],
    targets: [
        // Small C bridge to two private Apple frameworks, loaded at run time.
        .target(name: "CTrackpad", linkerSettings: [.linkedFramework("CoreFoundation")]),
        // All the decisions: zones, sliders, shapes, settings. No AppKit, so it can be unit tested.
        .target(name: "HoldPadCore"),
        // The menu bar app.
        .executableTarget(name: "HoldPad", dependencies: ["CTrackpad", "HoldPadCore"]),
        .testTarget(name: "HoldPadCoreTests", dependencies: ["HoldPadCore"]),
    ]
)
