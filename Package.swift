// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WhisperHot",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "WhisperHotLib",
            path: "Sources/WhisperHot",
            // The shipping dictation target contains only on-device engines.
            exclude: [
                "Transcription/Providers/OpenAICompatibleSTTProvider.swift",
                "Transcription/Providers/OpenRouterAudioProvider.swift",
                "PostProcessing/LLMPostProcessor.swift",
                "Networking/HTTPClient.swift"
            ]
        ),
        .executableTarget(
            name: "WhisperHot",
            dependencies: ["WhisperHotLib"],
            path: "Sources/WhisperHotApp"
        ),
        .testTarget(
            name: "WhisperHotTests",
            dependencies: ["WhisperHotLib"],
            path: "Tests/WhisperHotTests"
        )
    ]
)
