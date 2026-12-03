import AppKit
import Foundation

/// Encapsulates the full transcription pipeline: provider selection,
/// fallback, context routing, word replacements, and post-processing.
/// Extracted from MenuBarController to reduce god-object complexity.
///
///   AudioURL → TranscriptionCoordinator → TranscriptionResult
///
/// All methods are Sendable-safe for use in Task.detached.
struct TranscriptionCoordinator: Sendable {
    let service: TranscriptionService
    let postProcessor: LLMPostProcessor?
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
            NSLog("WhisperHot: pipeline phase=stt-end (\(raw.text.count) chars, fallback=\(raw.usedOfflineFallback))")

            try Task.checkCancellation()

            // Apply word replacements before post-processing
            let fixedText = wordReplacements.isEmpty
                ? raw.text
                : WordReplacement.applyAll(wordReplacements, to: raw.text)
            var finalResult = TranscriptionResult(
                text: fixedText,
                providerModel: raw.providerModel,
                postProcessing: raw.postProcessing,
                usedOfflineFallback: raw.usedOfflineFallback
            )

            // Skip post-processing if offline fallback was used
            if raw.usedOfflineFallback {
                NSLog("WhisperHot: offline fallback used, skipping post-processing")
            } else if let localLLM = localLLMProcessor, let ppOptions = postProcessingOptions {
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
            } else if let postProcessor, let ppOptions = postProcessingOptions {
                NSLog("WhisperHot: pipeline phase=pp-begin (cloud) %@", ppOptions.model)
                do {
                    let processed = try await postProcessor.process(
                        text: fixedText,
                        options: ppOptions
                    )
                    NSLog("WhisperHot: pipeline phase=pp-end (cloud ok)")
                    finalResult = TranscriptionResult(
                        text: processed,
                        providerModel: raw.providerModel,
                        postProcessing: .succeeded(
                            model: ppOptions.model,
                            preset: ppOptions.preset.rawValue
                        )
                    )
                } catch {
                    NSLog("WhisperHot: pipeline phase=pp-end (cloud failed)")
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

    // MARK: - Factory

    /// Build a coordinator from current Preferences snapshot.
    /// Must be called on the main actor (reads Preferences + Keychain).
    @MainActor
    static func fromPreferences(
        provider: TranscriptionProvider,
        recordingTarget: NSRunningApplication?,
        wantsRawOutput: Bool,
        forceOnDevice: Bool = false
    ) -> TranscriptionCoordinator {
        let localOnly = forceOnDevice || Preferences.onDeviceOnly
        let selectedProvider: TranscriptionProvider = localOnly ? .localWhisper : provider
        let primary = makeTranscriptionService(for: selectedProvider)
        let service: TranscriptionService
        if selectedProvider == .localWhisper {
            service = primary
        } else {
            service = FallbackTranscriptionService(
                primary: primary,
                fallback: makeLocalFallbackIfReady(),
                autoOfflineOnTimeout: Preferences.autoOfflineOnTimeout,
                autoOfflineTimeoutSeconds: Preferences.autoOfflineTimeoutSeconds
            )
        }

        let skipPostProcessing = wantsRawOutput || !Preferences.postProcessingEnabled
        let ppProvider: PostProcessingProvider = localOnly ? .localLLM : Preferences.ppProvider

        let postProcessor: LLMPostProcessor?
        let localLLMProcessor: LocalLLMProcessor?

        if skipPostProcessing {
            postProcessor = nil
            localLLMProcessor = nil
        } else if ppProvider == .localLLM {
            // Always construct the processor; let process() surface the
            // missingLocalBinary / missingLocalModel errors at run time so
            // the user sees a meaningful banner instead of silent skipping
            // when paths are empty.
            postProcessor = nil
            localLLMProcessor = LocalLLMProcessor(
                binaryPath: Preferences.localLLMBinaryPath,
                modelPath: Preferences.localLLMModelPath
            )
        } else if let endpoint = ppProvider.endpoint, let account = ppProvider.keychainAccount {
            postProcessor = LLMPostProcessor(
                endpoint: endpoint,
                apiKeyProvider: { try Keychain.readAPIKey(account: account) },
                extraHeaders: ppProvider.extraHeaders
            )
            localLLMProcessor = nil
        } else {
            postProcessor = nil
            localLLMProcessor = nil
        }

        var ppOptions = Preferences.currentPostProcessingOptions
        if !skipPostProcessing && Preferences.contextRoutingEnabled {
            let resolved = ContextRouter.resolve(
                target: recordingTarget,
                rules: Preferences.contextRules
            )
            ppOptions.preset = resolved
            NSLog("WhisperHot: context route → \(recordingTarget?.bundleIdentifier ?? "nil") → \(resolved.rawValue)")
        }
        let postProcessingOptions: PostProcessingOptions? = skipPostProcessing ? nil : ppOptions

        // vocabularyHints are read in MenuBarController and passed via TranscriptionOptions.prompt.
        let wordReplacements = Preferences.wordReplacements

        return TranscriptionCoordinator(
            service: service,
            postProcessor: postProcessor,
            localLLMProcessor: localLLMProcessor,
            postProcessingOptions: postProcessingOptions,
            wordReplacements: wordReplacements
        )
    }

    // MARK: - Provider factories

    private static func makeTranscriptionService(for provider: TranscriptionProvider) -> TranscriptionService {
        switch provider {
        case .openai:
            return OpenAICompatibleSTTProvider(
                endpoint: Endpoints.OpenAI.stt,
                model: Preferences.modelOpenAI,
                apiKeyProvider: { try Keychain.readAPIKey(account: .openAI) }
            )
        case .openRouter:
            return OpenRouterAudioProvider(
                model: Preferences.modelOpenRouter,
                apiKeyProvider: { try Keychain.readAPIKey(account: .openRouter) }
            )
        case .groq:
            return OpenAICompatibleSTTProvider(
                endpoint: Endpoints.Groq.stt,
                model: Preferences.modelGroq,
                apiKeyProvider: { try Keychain.readAPIKey(account: .groq) }
            )
        case .polzaAI:
            return OpenAICompatibleSTTProvider(
                endpoint: Endpoints.PolzaAI.stt,
                model: Preferences.modelOpenAI,
                apiKeyProvider: { try Keychain.readAPIKey(account: .polzaAI) }
            )
        case .localWhisper:
            return LocalWhisperProvider(
                binaryPath: Preferences.localWhisperBinaryPath,
                modelPath: Preferences.localWhisperModelPath
            )
        }
    }

    private static func makeLocalFallbackIfReady() -> TranscriptionService? {
        guard Preferences.isLocalWhisperReady else { return nil }
        return LocalWhisperProvider(
            binaryPath: Preferences.localWhisperBinaryPath,
            modelPath: Preferences.localWhisperModelPath
        )
    }
}
