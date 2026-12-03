import AppKit
import Foundation

/// Settings used by both the running local transcription and its status UI.
struct DictationRoute {
    let binaryPath = Preferences.localWhisperBinaryPath
    let modelPath = Preferences.localWhisperModelPath
    let model = Preferences.currentModel
    let editText: Bool

    init(raw: Bool = false) {
        editText = !raw && Preferences.postProcessingEnabled
    }

    func recognizer() -> LocalWhisperProvider {
        LocalWhisperProvider(binaryPath: binaryPath, modelPath: modelPath)
    }
}

struct TranscriptionCoordinator: Sendable {
    let service: TranscriptionService
    let localLLMProcessor: LocalLLMProcessor?
    let postProcessingOptions: PostProcessingOptions?
    let wordReplacements: [WordReplacement]

    /// Run the full pipeline: transcribe → word replace → post-process.
    enum Outcome: Sendable {
        case success(TranscriptionResult)
        case noSpeech
        case failure(String)

        /// Compact tag for log lines. Avoids dumping the full transcript or
        /// failure message into NSLog while still distinguishing happy vs
        /// sad path in retrospective hang investigations.
        var logTag: String {
            switch self {
            case .success: return "success"
            case .noSpeech: return "no-speech"
            case .failure: return "failure"
            }
        }
    }

    func run(audioURL: URL, options: TranscriptionOptions) async -> Outcome {
        do {
            if try RecordingSilenceDetector.isSilent(audioURL) { return .noSpeech }
            try Task.checkCancellation()
            NSLog("WhisperHot: pipeline phase=stt-begin")
            let raw = try await service.transcribe(audioURL: audioURL, options: options)
            NSLog("WhisperHot: pipeline phase=stt-end (\(raw.text.count) chars)")

            try Task.checkCancellation()

            // Apply word replacements before post-processing
            let fixedText = wordReplacements.isEmpty
                ? raw.text
                : WordReplacement.applyAll(wordReplacements, to: raw.text)
            var finalResult = TranscriptionResult(text: fixedText, providerModel: raw.providerModel)
            if let localLLM = localLLMProcessor, let ppOptions = postProcessingOptions {
                NSLog("WhisperHot: pipeline phase=pp-begin (local-llm)")
                do {
                    let processed = try await localLLM.process(text: fixedText, options: ppOptions)
                    NSLog("WhisperHot: pipeline phase=pp-end (local-llm ok)")
                    finalResult = TranscriptionResult(
                        text: processed,
                        providerModel: raw.providerModel,
                        postProcessing: .succeeded(model: "local-llm", preset: ppOptions.preset.rawValue)
                    )
                } catch {
                    NSLog("WhisperHot: pipeline phase=pp-end (local-llm failed)")
                    finalResult = TranscriptionResult(
                        text: fixedText,
                        providerModel: raw.providerModel,
                        postProcessing: .failed(reason: error.localizedDescription)
                    )
                }
            }

            try Task.checkCancellation()
            return .success(finalResult)
        } catch {
            NSLog("WhisperHot: pipeline phase=stt-failed %@", error.localizedDescription)
            return .failure(error.localizedDescription)
        }
    }

    @MainActor
    static func fromPreferences(route: DictationRoute, recordingTarget: NSRunningApplication?) -> TranscriptionCoordinator {
        var options = Preferences.currentPostProcessingOptions
        if route.editText && Preferences.contextRoutingEnabled {
            options.preset = ContextRouter.resolve(target: recordingTarget, rules: Preferences.contextRules)
        }
        let editor = route.editText ? LocalLLMProcessor(
            binaryPath: Preferences.localLLMBinaryPath,
            modelPath: Preferences.localLLMModelPath
        ) : nil
        return TranscriptionCoordinator(
            service: route.recognizer(),
            localLLMProcessor: editor,
            postProcessingOptions: route.editText ? options : nil,
            wordReplacements: Preferences.wordReplacements
        )
    }
}
