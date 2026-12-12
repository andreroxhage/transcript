// swift-tools-version: 6.2
import PackageDescription

// The Mac app's logic with no UI: the transcript format, vocabulary, anonymization. The app imports it as `TranscribeKit`.
let package = Package(
    name: "TranscribeKit",
    platforms: [.macOS(.v26)],
    products: [.library(name: "TranscribeKit", targets: ["TranscribeKit"])],
    targets: [
        .target(name: "TranscribeKit"),
        .testTarget(name: "TranscribeKitTests", dependencies: ["TranscribeKit"], resources: [.copy("Fixtures/golden.json")]),
    ]
)
