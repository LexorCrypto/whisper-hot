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
                let text = try await child.output(input: .file(audioURL))
                return TranscriptionResult(text: text, providerModel: model)
            } catch OfflineCommand.Failure.outputLimitExceeded {
                throw OfflineCommand.Failure.outputLimitExceeded
            } catch {
                child.cancel()
                try Task.checkCancellation()
                // A replaced binary, broken pipe, or CLI without WAV-stdin
                // support still has the original file-based invocation.
            }
        }

        try Task.checkCancellation()
        do {
            let child = try command.launch(audioFile: audioURL)
            let text = try await child.output()
            return TranscriptionResult(text: text, providerModel: model)
        } catch is CancellationError {
            throw CancellationError()
        } catch OfflineCommand.Failure.emptyOutput {
            throw TranscriptionError.emptyTranscript
        } catch OfflineCommand.Failure.outputLimitExceeded {
            throw OfflineCommand.Failure.outputLimitExceeded
        } catch OfflineCommand.Failure.exited(let code) {
            throw TranscriptionError.localProcessFailed(exitCode: code)
        } catch {
            try Task.checkCancellation()
            throw TranscriptionError.localExecutionFailed
        }
    }

    private func command(for options: TranscriptionOptions) -> WhisperCLICommand {
        WhisperCLICommand(binaryPath: binaryPath, modelPath: modelPath,
                          language: options.language.rawValue, prompt: options.prompt)
    }
}
