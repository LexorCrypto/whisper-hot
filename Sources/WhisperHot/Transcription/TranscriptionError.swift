import Foundation

enum TranscriptionError: LocalizedError {
    case audioFileUnreadable(underlying: Error)
    case emptyTranscript
    case localBinaryNotFound(path: String)
    case localModelNotFound(path: String)
    case localProcessFailed(exitCode: Int32)
    case localExecutionFailed

    var errorDescription: String? {
        switch self {
        case .audioFileUnreadable(let err):
            return "Could not read the recorded audio file: \(err.localizedDescription)"
        case .emptyTranscript:
            return "Transcription returned an empty text."
        case .localBinaryNotFound(let path):
            return path.isEmpty
                ? "Local Whisper binary path is not set. Open Settings and point it at your whisper.cpp executable."
                : "Local Whisper binary not found or not executable at \(path)."
        case .localModelNotFound(let path):
            return path.isEmpty
                ? "Local Whisper model path is not set. Open Settings and point it at a GGML model file."
                : "Local Whisper model not found at \(path)."
        case .localProcessFailed(let exitCode):
            return "Local Whisper exited with code \(exitCode). Check the configured model and CLI."
        case .localExecutionFailed:
            return "Could not run local Whisper. Check the configured executable and model in Settings."
        }
    }
}
