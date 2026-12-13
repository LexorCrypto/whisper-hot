import Foundation

/// Runs text post-processing locally via llama.cpp CLI subprocess.
/// Uses the configured local executable and GGUF model.
final class LocalLLMProcessor: Sendable {
    private let binaryPath: String
    private let modelPath: String

    init(binaryPath: String, modelPath: String) {
        self.binaryPath = (binaryPath as NSString).expandingTildeInPath
        self.modelPath = (modelPath as NSString).expandingTildeInPath
    }

    /// Process text through local LLM. Constructs a prompt from the
    /// preset's system prompt + user text, runs llama-cli, returns
    /// the cleaned text.
    func process(text: String, options: PostProcessingOptions) async throws -> String {
        guard !binaryPath.isEmpty,
              FileManager.default.isExecutableFile(atPath: binaryPath) else {
            throw PostProcessingError.missingLocalBinary(path: binaryPath)
        }
        guard !modelPath.isEmpty,
              FileManager.default.isReadableFile(atPath: modelPath) else {
            throw PostProcessingError.missingLocalModel(path: modelPath)
        }

        let systemPrompt = options.preset.systemPrompt(custom: options.customPrompt)
        let fullPrompt = """
        <|system|>
        \(systemPrompt)
        <|user|>
        \(text)
        <|assistant|>
        """

        return try await runLlama(prompt: fullPrompt)
    }

    private func runLlama(prompt: String) async throws -> String {
        let arguments = [
            "-m", modelPath,
            "--prompt-cache-all", "-n", "512", "--temp", "0.1",
            "--no-display-prompt", "-f", "/dev/stdin"
        ]
        do {
            try Task.checkCancellation()
            let process = try OfflineCommand(executable: binaryPath,
                                             arguments: arguments, acceptsInput: true)
            return try await process.output(input: .text(prompt))
        } catch is CancellationError {
            throw CancellationError()
        } catch OfflineCommand.Failure.emptyOutput {
            throw PostProcessingError.emptyResponse
        } catch {
            try Task.checkCancellation()
            throw PostProcessingError.localProcessFailed(underlying: error)
        }
    }
}
