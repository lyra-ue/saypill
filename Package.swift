// swift-tools-version: 6.2
import PackageDescription
let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]
let package = Package(
    name: "SayPill", platforms: [.macOS(.v14)],
    // traits: [] leaves out the text-to-speech, speaker and prebuilt number-formatting parts.
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: [])],
    targets: [
        .target(name: "SayPillKit", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")], swiftSettings: v5),
        .executableTarget(name: "SayPill", dependencies: ["SayPillKit"], swiftSettings: v5),
        .executableTarget(name: "saypill-dev", dependencies: ["SayPillKit"], swiftSettings: v5),
        .testTarget(name: "SayPillKitTests", dependencies: ["SayPillKit"], swiftSettings: v5),
    ]
)
