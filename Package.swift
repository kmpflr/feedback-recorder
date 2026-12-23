// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FeedbackRecorder",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Speaker detection. Only the diarizer: without the trait list this also builds text-to-speech
        // and links a prebuilt text-normalization binary.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["Diarizer"]),
    ],
    targets: [
        .target(
            name: "FeedbackCore",
            path: "Sources/FeedbackCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "FeedbackRecorder",
            dependencies: ["FeedbackCore", .product(name: "FluidAudio", package: "FluidAudio")],
            path: "Sources/FeedbackRecorder",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFAudio"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Speech"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "FeedbackCoreTests",
            dependencies: ["FeedbackCore"],
            path: "Tests/FeedbackCoreTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
