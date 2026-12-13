import Foundation

/// Language hint for local speech recognition.
enum TranscriptionLanguage: String, Codable, Equatable {
    case auto
    case en
    case ru
    case lv
    case de
    case fr
    case es
    case it
    case pt
    case pl
    case tr
    case uk
    case ja
    case ko
    case zh
}

struct TranscriptionOptions: Equatable {
    var language: TranscriptionLanguage = .auto
    /// Optional prompt to bias the transcription (names, domain terms, etc.).
    var prompt: String? = nil
}

struct TranscriptionResult: Equatable, Sendable {
    let text: String
    let providerModel: String
    var postProcessing: PostProcessingOutcome? = nil
}

/// What happened to a transcript after the raw STT result was handed off to
/// optional LLM cleanup.
/// - `nil` on `TranscriptionResult.postProcessing` means "feature disabled /
///   not applicable".
enum PostProcessingOutcome: Equatable, Sendable {
    case succeeded(model: String, preset: String)
    case failed(reason: String)
}

/// A single-call speech-to-text provider. Implementations must be thread-safe
/// because they will be invoked from async code on arbitrary executors.
protocol TranscriptionService: Sendable {
    func transcribe(audioURL: URL, options: TranscriptionOptions) async throws -> TranscriptionResult
}
