import Carbon.HIToolbox
import Foundation

/// Central namespace for every user-facing preference backed by UserDefaults.
/// SwiftUI code binds via `@AppStorage(Preferences.Key.X)`; non-SwiftUI code
/// reads via the typed accessors below.
public enum Preferences {
    enum Key {
        static let localWhisperBinaryPath = "WhisperHot.localWhisperBinaryPath"
        static let localWhisperModelPath = "WhisperHot.localWhisperModelPath"
        static let language = "WhisperHot.language"
        static let autoPaste = "WhisperHot.autoPaste"
        static let sounds = "WhisperHot.sounds"
        static let indicatorStyle = "WhisperHot.indicatorStyle"
        static let postProcessingEnabled = "WhisperHot.postProcessingEnabled"
        static let postProcessingPreset = "WhisperHot.postProcessingPreset"
        static let postProcessingCustomPrompt = "WhisperHot.postProcessingCustomPrompt"
        static let historyEnabled = "WhisperHot.historyEnabled"
        static let historyRetentionDays = "WhisperHot.historyRetentionDays"
        static let historyMaxEntries = "WhisperHot.historyMaxEntries"
        static let audioRetention = "WhisperHot.audioRetention"
        static let fnKeyEnabled = "WhisperHot.fnKeyEnabled"
        static let hotkeyKeyCode = "WhisperHot.hotkeyKeyCode"
        static let hotkeyModifiers = "WhisperHot.hotkeyModifiers"
        static let contextRoutingEnabled = "WhisperHot.contextRoutingEnabled"
        static let contextRules = "WhisperHot.contextRules"
        static let localLLMBinaryPath = "WhisperHot.localLLMBinaryPath"
        static let localLLMModelPath = "WhisperHot.localLLMModelPath"
        static let vocabularyHints = "WhisperHot.vocabularyHints"
        static let wordReplacements = "WhisperHot.wordReplacements"
        static let appLanguage = "WhisperHot.appLanguage"
    }

    enum Defaults {
        static let localWhisperBinaryPath = ""
        static let localWhisperModelPath = ""
        static let language = TranscriptionLanguage.auto.rawValue
        static let autoPaste = true
        static let sounds = true
        static let indicatorStyle = IndicatorStyle.minimal.rawValue
        static let postProcessingEnabled = false
        static let postProcessingPreset = PostProcessingPreset.cleanup.rawValue
        static let postProcessingCustomPrompt = ""
        static let historyEnabled = false
        /// 0 = keep forever (subject to max-entries cap).
        static let historyRetentionDays = 0
        static let historyMaxEntries = 100
        static let audioRetention = AudioRetention.immediate.rawValue
        static let fnKeyEnabled = false
        static let hotkeyKeyCode = kVK_ANSI_5
        static let hotkeyModifiers = cmdKey | optionKey
        static let contextRoutingEnabled = false
        static let appLanguage = AppLanguage.ru.rawValue
        static let vocabularyHints = ""
        static let localLLMBinaryPath = ""
        static let localLLMModelPath = ""
    }

    /// Register baseline defaults so first-run reads return sensible values
    /// instead of false/empty. Call exactly once at launch.
    public static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.localWhisperBinaryPath: Defaults.localWhisperBinaryPath,
            Key.localWhisperModelPath: Defaults.localWhisperModelPath,
            Key.language: Defaults.language,
            Key.autoPaste: Defaults.autoPaste,
            Key.sounds: Defaults.sounds,
            Key.indicatorStyle: Defaults.indicatorStyle,
            Key.postProcessingEnabled: Defaults.postProcessingEnabled,
            Key.postProcessingPreset: Defaults.postProcessingPreset,
            Key.postProcessingCustomPrompt: Defaults.postProcessingCustomPrompt,
            Key.historyEnabled: Defaults.historyEnabled,
            Key.historyRetentionDays: Defaults.historyRetentionDays,
            Key.historyMaxEntries: Defaults.historyMaxEntries,
            Key.audioRetention: Defaults.audioRetention,
            Key.fnKeyEnabled: Defaults.fnKeyEnabled,
            Key.hotkeyKeyCode: Defaults.hotkeyKeyCode,
            Key.hotkeyModifiers: Defaults.hotkeyModifiers,
            Key.contextRoutingEnabled: Defaults.contextRoutingEnabled,
            Key.appLanguage: Defaults.appLanguage,
            Key.vocabularyHints: Defaults.vocabularyHints,
            Key.localLLMBinaryPath: Defaults.localLLMBinaryPath,
            Key.localLLMModelPath: Defaults.localLLMModelPath
        ])
    }

    static var localWhisperBinaryPath: String {
        UserDefaults.standard.string(forKey: Key.localWhisperBinaryPath) ?? Defaults.localWhisperBinaryPath
    }

    static var localWhisperModelPath: String {
        UserDefaults.standard.string(forKey: Key.localWhisperModelPath) ?? Defaults.localWhisperModelPath
    }

    /// Both local assets must be present before recording.
    static var isLocalWhisperReady: Bool {
        let bin = localWhisperBinaryPath
        let model = localWhisperModelPath
        guard !bin.isEmpty, !model.isEmpty else { return false }
        let files = FileManager.default
        func isRegularFile(_ path: String) -> Bool {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        return isRegularFile(bin) && files.isExecutableFile(atPath: bin)
            && isRegularFile(model) && files.isReadableFile(atPath: model)
    }

    static var currentModel: String {
        let path = localWhisperModelPath
        guard !path.isEmpty else { return "Whisper" }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    static var language: TranscriptionLanguage {
        let raw = UserDefaults.standard.string(forKey: Key.language) ?? Defaults.language
        return TranscriptionLanguage(rawValue: raw) ?? .auto
    }

    static var autoPaste: Bool {
        UserDefaults.standard.bool(forKey: Key.autoPaste)
    }

    static var sounds: Bool {
        UserDefaults.standard.bool(forKey: Key.sounds)
    }

    static var indicatorStyle: IndicatorStyle {
        let raw = UserDefaults.standard.string(forKey: Key.indicatorStyle) ?? Defaults.indicatorStyle
        return IndicatorStyle(rawValue: raw) ?? .minimal
    }

    // MARK: - Post-processing accessors

    static var postProcessingEnabled: Bool {
        UserDefaults.standard.bool(forKey: Key.postProcessingEnabled)
    }

    static var postProcessingPreset: PostProcessingPreset {
        let raw = UserDefaults.standard.string(forKey: Key.postProcessingPreset) ?? Defaults.postProcessingPreset
        return PostProcessingPreset(rawValue: raw) ?? .cleanup
    }

    static var postProcessingCustomPrompt: String {
        UserDefaults.standard.string(forKey: Key.postProcessingCustomPrompt) ?? Defaults.postProcessingCustomPrompt
    }

    /// Vocabulary hints passed to the STT provider as a prompt bias.
    /// Comma-separated technical terms: "commit, deploy, push, Codex".
    static var vocabularyHints: String {
        UserDefaults.standard.string(forKey: Key.vocabularyHints) ?? Defaults.vocabularyHints
    }

    /// Word replacements applied after transcription. Stored as JSON
    /// array of {"from":"коммит","to":"commit"} objects.
    static var wordReplacements: [WordReplacement] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Key.wordReplacements) else {
                return WordReplacement.defaults
            }
            return (try? JSONDecoder().decode([WordReplacement].self, from: data)) ?? WordReplacement.defaults
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Key.wordReplacements)
            }
        }
    }

    static var localLLMBinaryPath: String {
        UserDefaults.standard.string(forKey: Key.localLLMBinaryPath) ?? Defaults.localLLMBinaryPath
    }

    static var localLLMModelPath: String {
        UserDefaults.standard.string(forKey: Key.localLLMModelPath) ?? Defaults.localLLMModelPath
    }

    /// Snapshots the current post-processing configuration into a Sendable
    /// struct so it can be handed off to a detached task without capturing
    /// UserDefaults lookups.
    static var currentPostProcessingOptions: PostProcessingOptions {
        PostProcessingOptions(
            preset: postProcessingPreset,
            customPrompt: postProcessingCustomPrompt
        )
    }

    // MARK: - History accessors

    static var historyEnabled: Bool {
        UserDefaults.standard.bool(forKey: Key.historyEnabled)
    }

    static var historyRetentionDays: Int {
        let raw = UserDefaults.standard.integer(forKey: Key.historyRetentionDays)
        return max(0, raw)
    }

    static var historyMaxEntries: Int {
        let raw = UserDefaults.standard.integer(forKey: Key.historyMaxEntries)
        return raw > 0 ? raw : Defaults.historyMaxEntries
    }

    // MARK: - Audio retention

    static var audioRetention: AudioRetention {
        let raw = UserDefaults.standard.string(forKey: Key.audioRetention) ?? Defaults.audioRetention
        return AudioRetention(rawValue: raw) ?? .immediate
    }

    static var fnKeyEnabled: Bool {
        UserDefaults.standard.bool(forKey: Key.fnKeyEnabled)
    }

    // MARK: - Context routing

    static var contextRoutingEnabled: Bool {
        UserDefaults.standard.bool(forKey: Key.contextRoutingEnabled)
    }

    /// The user's context routing rules, decoded from JSON in UserDefaults.
    /// Falls back to the built-in defaults if nothing is saved yet.
    static var contextRules: [ContextRule] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Key.contextRules) else {
                return ContextRule.defaults
            }
            do {
                return try JSONDecoder().decode([ContextRule].self, from: data)
            } catch {
                NSLog("WhisperHot: failed to decode context rules → \(error.localizedDescription)")
                return ContextRule.defaults
            }
        }
        set {
            do {
                let data = try JSONEncoder().encode(newValue)
                UserDefaults.standard.set(data, forKey: Key.contextRules)
            } catch {
                NSLog("WhisperHot: failed to encode context rules → \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Hotkey

    /// Virtual key code for the Carbon hotkey. `kVK_ANSI_A == 0`, so we can't
    /// use "zero means unset" semantics here — `registerDefaults()` guarantees
    /// this is always populated on first read.
    static var hotkeyKeyCode: Int {
        validKeyCode(UserDefaults.standard.integer(forKey: Key.hotkeyKeyCode))
    }

    static func validKeyCode(_ code: Int) -> Int {
        (0...127).contains(code) ? code : Defaults.hotkeyKeyCode
    }

    /// Carbon modifier mask (cmdKey | optionKey | …). A zero mask is invalid
    /// for a global hotkey (would let a lone keypress fire anywhere), so we
    /// substitute the default.
    static var hotkeyModifiers: Int {
        validModifiers(UserDefaults.standard.integer(forKey: Key.hotkeyModifiers))
    }

    static func validModifiers(_ raw: Int) -> Int {
        let valid = cmdKey | optionKey | controlKey
        guard raw >= 0, raw & valid != 0, raw & ~(valid | shiftKey) == 0 else {
            return Defaults.hotkeyModifiers
        }
        return raw
    }

    static var hotkeyCombo: HotkeyManager.Combo {
        HotkeyManager.Combo(
            keyCode: UInt32(hotkeyKeyCode),
            modifiers: UInt32(hotkeyModifiers)
        )
    }
}

/// Policy for how long raw WAV files linger in ~/Library/Caches/WhisperHot/
/// after the transcription request that produced them. Audio files can
/// contain anything the user said, so the default is `.immediate`.
enum AudioRetention: String, CaseIterable, Identifiable, Sendable {
    /// Delete as soon as a successful transcription returns. On failure,
    /// the file is kept so the user (or a startup sweep) can retry — but
    /// no longer than `.oneHour`.
    case immediate
    case oneHour
    case oneDay
    case untilQuit
    case forever

    var id: String { rawValue }

    /// Max age for startup sweep. `nil` means "no age-based sweep" —
    /// either nothing to do (forever) or handled at quit (untilQuit).
    var sweepMaxAgeSeconds: TimeInterval? {
        switch self {
        case .immediate: return 3600            // stragglers from failed runs
        case .oneHour: return 3600
        case .oneDay: return 86_400
        case .untilQuit: return nil
        case .forever: return nil
        }
    }
}

/// Recording indicator style. Block 9 renders the actual UI for each;
/// Block 8 persists the choice.
enum IndicatorStyle: String, CaseIterable, Identifiable {
    case minimal
    case medium

    var id: String { rawValue }
}
