// swift-tools-version: 6.1
import PackageDescription

// FluidAudio's text-to-speech, diarisation and text-normalisation code is never used here.
// Swift 6.2+ can leave it out, which keeps the app under its 15 MB budget.
#if compiler(>=6.2)
let fluidAudio = Package.Dependency.package(
    url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: [])
#else
let fluidAudio = Package.Dependency.package(
    url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7")
#endif

let package = Package(
    name: "Holdfast",
    platforms: [.macOS(.v14)],
    dependencies: [fluidAudio],
    targets: [
        // Pure logic with no UI, audio or model dependencies, so it is quick to test.
        .target(name: "HoldfastCore"),
        // Speech recognition. Separate from the app so the eval harness can reuse it.
        .target(
            name: "HoldfastSpeech",
            dependencies: ["HoldfastCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(
            name: "Holdfast",
            dependencies: ["HoldfastCore", "HoldfastSpeech"]),
        .testTarget(name: "HoldfastCoreTests", dependencies: ["HoldfastCore"]),
    ]
)
