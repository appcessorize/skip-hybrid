// swift-tools-version: 6.2
import PackageDescription

// TranscriptionBenchKit targets macOS as well as iOS so `swift test` runs the
// whole domain layer from the command line. See DECISIONS.md.
//
// AdDetectionKit is a SEPARATE target on purpose. It talks to the network;
// TranscriptionBenchKit never does. The dependency runs one way only, so
// "Parakeet and Whisper work in Airplane Mode" stays a checkable property.
let package = Package(
    name: "TranscriptionBenchKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "TranscriptionBenchKit", targets: ["TranscriptionBenchKit"]),
        .library(name: "AdDetectionKit", targets: ["AdDetectionKit"]),
        .library(name: "PodcastDirectoryKit", targets: ["PodcastDirectoryKit"]),
        .executable(name: "benchcli", targets: ["benchcli"]),
    ],
    targets: [
        .target(name: "TranscriptionBenchKit"),
        .target(name: "AdDetectionKit", dependencies: ["TranscriptionBenchKit"]),
        // Podcast directory. Networking again — kept out of TranscriptionBenchKit.
        .target(name: "PodcastDirectoryKit"),
        // macOS harness: transcribe and classify from the command line, so
        // prompt iteration does not require a build-install-launch cycle.
        .executableTarget(name: "benchcli",
                          dependencies: ["TranscriptionBenchKit", "AdDetectionKit"]),
        .testTarget(
            name: "TranscriptionBenchKitTests",
            dependencies: ["TranscriptionBenchKit"]
        ),
        .testTarget(
            name: "AdDetectionKitTests",
            dependencies: ["AdDetectionKit", "TranscriptionBenchKit"]
        )
    ]
)
