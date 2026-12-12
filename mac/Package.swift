// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Transcribe",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../core"),
        // Speaker diarization on the Neural Engine (pyannote community-1 pipeline in CoreML).
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.2", traits: ["Diarizer"]),
    ],
    targets: [
        .executableTarget(
            name: "Transcribe",
            dependencies: [.product(name: "TranscribeKit", package: "core"), .product(name: "FluidAudio", package: "FluidAudio")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
