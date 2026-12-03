import Foundation

/// Runs text post-processing locally via llama.cpp CLI subprocess.
/// Fully offline — no network calls. Requires the user to install
/// llama.cpp and download a GGUF model.
///
/// Usage: same interface as LLMPostProcessor.process() but runs
/// llama-cli as a subprocess instead of making HTTP calls.
final class LocalLLMProcessor: @unchecked Sendable {
    private let binaryPath: String
    private let modelPath: String

    init(binaryPath: String, modelPath: String) {
        self.binaryPath = binaryPath
        self.modelPath = modelPath
    }

    /// Process text through local LLM. Constructs a prompt from the
    /// preset's system prompt + user text, runs llama-cli, returns
    /// the cleaned text.
    func process(text: String, options: PostProcessingOptions) async throws -> String {
        // Validate against the same expanded paths runLlama() will execute,
        // otherwise a user-typed "~/models/foo.gguf" (which Settings even
        // suggests as the example placeholder) would fail validation while
        // being perfectly valid at execution time.
        let expandedBinary = (binaryPath as NSString).expandingTildeInPath
        let expandedModel = (modelPath as NSString).expandingTildeInPath
        guard !binaryPath.isEmpty,
              FileManager.default.isExecutableFile(atPath: expandedBinary) else {
            throw PostProcessingError.missingLocalBinary(path: binaryPath)
        }
        guard !modelPath.isEmpty,
              FileManager.default.fileExists(atPath: expandedModel) else {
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
            "-m", (modelPath as NSString).expandingTildeInPath,
            "--prompt-cache-all", "-n", "512", "--temp", "0.1",
            "--no-display-prompt", "-f", "/dev/stdin"
        ]
        do {
            try Task.checkCancellation()
            let process = try OfflineCommand(executable: (binaryPath as NSString).expandingTildeInPath,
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
