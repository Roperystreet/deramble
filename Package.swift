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
    name: "Deramble",
    platforms: [.macOS(.v14)],
    dependencies: [fluidAudio],
    targets: [
        // Pure logic with no UI, audio or model dependencies, so it is quick to test.
        .target(name: "DerambleCore"),
        // Speech recognition. Separate from the app so the eval harness can reuse it.
        .target(
            name: "DerambleSpeech",
            dependencies: ["DerambleCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        // On-device text cleanup.
        .target(name: "DerambleLocalModel", dependencies: ["DerambleCore", "llama"]),
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13331/llama-b13331-xcframework.zip",
            checksum: "68d2625f8d13e1ed2f4e81202e165f13563b06fd049dec0bb22f4b413655bd68"),
        .executableTarget(
            name: "Deramble",
            dependencies: ["DerambleCore", "DerambleSpeech", "DerambleLocalModel"]),
        .testTarget(name: "DerambleCoreTests", dependencies: ["DerambleCore"]),
    ]
)
