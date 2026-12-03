import Foundation

/// Runs the selected local whisper.cpp CLI. The stock Homebrew CLI can load
/// the model during recording, then receive the finalized WAV on stdin.
final class LocalWhisperProvider: TranscriptionService {
    private let binaryPath: String
    private let modelPath: String
    private let preparation: WhisperCLIPreparation

    init(binaryPath: String, modelPath: String, preparation: WhisperCLIPreparation = .shared) {
        self.binaryPath = binaryPath
        self.modelPath = modelPath
        self.preparation = preparation
    }

    @discardableResult
    func prepare(options: TranscriptionOptions) -> UUID {
        preparation.prepare(command(for: options))
    }

    static func cancelPreparation(_ id: UUID) {
        WhisperCLIPreparation.shared.cancel(id)
    }

    func transcribe(audioURL: URL, options: TranscriptionOptions) async throws -> TranscriptionResult {
        try Task.checkCancellation()
        guard !binaryPath.isEmpty, FileManager.default.isExecutableFile(atPath: binaryPath) else {
            throw TranscriptionError.localBinaryNotFound(path: binaryPath)
        }
        guard !modelPath.isEmpty, FileManager.default.isReadableFile(atPath: modelPath) else {
            throw TranscriptionError.localModelNotFound(path: modelPath)
        }
        guard FileManager.default.isReadableFile(atPath: audioURL.path) else {
            throw TranscriptionError.audioFileUnreadable(underlying: CocoaError(.fileReadNoSuchFile))
        }

        let command = command(for: options)
        let model = "local/\(URL(fileURLWithPath: modelPath).lastPathComponent)"
        if let child = await preparation.take(command) {
            do {
                let text = try await child.transcript(feeding: audioURL)
                return TranscriptionResult(text: text, providerModel: model)
            } catch {
                child.cancel()
                try Task.checkCancellation()
                // A replaced binary, broken pipe, or CLI without WAV-stdin
                // support still has the original file-based invocation.
            }
        }

        try Task.checkCancellation()
        let child = try WhisperCLIProcess(command: command, audioFile: audioURL)
        let text = try await child.transcript(feeding: nil)
        return TranscriptionResult(text: text, providerModel: model)
    }

    private func command(for options: TranscriptionOptions) -> WhisperCLICommand {
        WhisperCLICommand(binaryPath: binaryPath, modelPath: modelPath,
                          language: options.language.rawValue, prompt: options.prompt)
    }
}
