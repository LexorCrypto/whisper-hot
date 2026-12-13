import AppKit
import ServiceManagement
import SwiftUI

extension Notification.Name {
    static let whisperHotDidWipeAudio = Notification.Name("WhisperHot.didWipeAudio")
}

enum SettingsSection: Hashable {
    case recording
    case speechModel
    case vocabulary
    case postProcessing
    case hotkey
    case historyPrivacy
    case updates

    var label: String {
        switch self {
        case .recording: return L10n.recording
        case .speechModel: return L10n.speechModel
        case .vocabulary: return L10n.vocabulary
        case .postProcessing: return L10n.postProcessing
        case .hotkey: return L10n.hotkey
        case .historyPrivacy: return L10n.mainPrivacySettings
        case .updates: return L10n.sectionUpdates
        }
    }

    var icon: String {
        switch self {
        case .recording: return "mic.fill"
        case .speechModel: return "cpu"
        case .vocabulary: return "character.book.closed"
        case .postProcessing: return "wand.and.stars"
        case .hotkey: return "keyboard"
        case .historyPrivacy: return "lock.shield"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

struct SettingsView: View {
    let section: SettingsSection
    @ObservedObject var whisperInstaller: WhisperInstaller
    @ObservedObject var updateChecker: UpdateChecker
    let activeShortcut: String

    @AppStorage(Preferences.Key.localWhisperBinaryPath) private var localBinaryPath: String = ""
    @AppStorage(Preferences.Key.localWhisperModelPath) private var localModelPath: String = ""
    @AppStorage(Preferences.Key.language) private var language: TranscriptionLanguage = .auto
    @AppStorage(Preferences.Key.autoPaste) private var autoPaste: Bool = Preferences.Defaults.autoPaste
    @AppStorage(Preferences.Key.sounds) private var sounds: Bool = Preferences.Defaults.sounds
    @AppStorage(Preferences.Key.indicatorStyle) private var indicatorStyle: IndicatorStyle = .minimal
    @AppStorage(Preferences.Key.postProcessingEnabled) private var postProcessingEnabled: Bool = Preferences.Defaults.postProcessingEnabled
    @AppStorage(Preferences.Key.postProcessingPreset) private var postProcessingPreset: PostProcessingPreset = .cleanup
    @AppStorage(Preferences.Key.postProcessingCustomPrompt) private var postProcessingCustomPrompt: String = ""
    @AppStorage(Preferences.Key.historyEnabled) private var historyEnabled: Bool = Preferences.Defaults.historyEnabled
    @AppStorage(Preferences.Key.historyRetentionDays) private var historyRetentionDays: Int = Preferences.Defaults.historyRetentionDays
    @AppStorage(Preferences.Key.historyMaxEntries) private var historyMaxEntries: Int = Preferences.Defaults.historyMaxEntries
    @AppStorage(Preferences.Key.audioRetention) private var audioRetention: AudioRetention = .immediate
    @AppStorage(Preferences.Key.fnKeyEnabled) private var fnKeyEnabled: Bool = Preferences.Defaults.fnKeyEnabled
    @AppStorage(Preferences.Key.hotkeyKeyCode) private var hotkeyKeyCode: Int = Preferences.Defaults.hotkeyKeyCode
    @AppStorage(Preferences.Key.hotkeyModifiers) private var hotkeyModifiers: Int = Preferences.Defaults.hotkeyModifiers
    @AppStorage(Preferences.Key.contextRoutingEnabled) private var contextRoutingEnabled: Bool = Preferences.Defaults.contextRoutingEnabled
    @AppStorage(Preferences.Key.localLLMBinaryPath) private var localLLMBinaryPath: String = ""
    @AppStorage(Preferences.Key.localLLMModelPath) private var localLLMModelPath: String = ""
    @AppStorage(Preferences.Key.appLanguage) private var appLanguage: AppLanguage = .ru

    @State private var launchAtLoginEnabled: Bool = LaunchAtLoginController.isEnabled
    @State private var launchAtLoginStatus: String = LaunchAtLoginController.statusDescription
    /// When true, the next onChange for `launchAtLoginEnabled` is the
    /// programmatic revert we triggered ourselves, not a fresh user click.
    /// Skip the side effect so we don't re-enter register()/unregister().
    @State private var suppressLaunchAtLoginChange: Bool = false

    @State private var contextRules: [ContextRule] = Preferences.contextRules
    @AppStorage(Preferences.Key.vocabularyHints) private var vocabularyHints: String = ""
    @State private var wordReplacements: [WordReplacement] = Preferences.wordReplacements
    @State private var showManualWhisperPaths = false
    @State private var confirmRuleReset = false
    @State private var confirmAudioWipe = false
    @State private var confirmVocabularyReset = false

    var body: some View {
        Group {
            switch section {
            case .recording: recordingTab
            case .speechModel: modelTab
            case .vocabulary: vocabularyTab
            case .postProcessing: postProcessingTab
            case .hotkey: hotkeyTab
            case .historyPrivacy: historyPrivacyTab
            case .updates: updatesTab
            }
        }
        .onAppear { refreshLaunchAtLoginState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLaunchAtLoginState()
        }
    }

    // MARK: - Tab: Recording

    private var recordingTab: some View {
        Form {
            Section(L10n.interfaceLanguage) {
                Picker(L10n.interfaceLanguage, selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
            }

            Section(L10n.language) {
                SpeechLanguagePicker(selection: $language)
                Text(L10n.languageHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.afterTranscription) {
                Toggle(L10n.autoPasteToggle, isOn: $autoPaste)
                Toggle(L10n.soundChimesToggle, isOn: $sounds)
                Text(L10n.autoPasteHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.indicator) {
                Picker(L10n.style, selection: $indicatorStyle) {
                    ForEach(IndicatorStyle.allCases) { style in
                        Text(L10n.indicatorStyleName(style)).tag(style)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            Section(L10n.startup) {
                Toggle(L10n.launchAtLogin, isOn: $launchAtLoginEnabled)
                    .onChange(of: launchAtLoginEnabled) { newValue in
                        if suppressLaunchAtLoginChange {
                            suppressLaunchAtLoginChange = false
                            return
                        }

                        var failureMessage: String?
                        do {
                            try LaunchAtLoginController.setEnabled(newValue)
                        } catch {
                            failureMessage = LaunchAtLoginController.describe(error: error)
                        }

                        let actual = LaunchAtLoginController.isEnabled
                        if actual != launchAtLoginEnabled {
                            suppressLaunchAtLoginChange = true
                            launchAtLoginEnabled = actual
                        }
                        launchAtLoginStatus = failureMessage ?? LaunchAtLoginController.statusDescription
                    }
                if !launchAtLoginStatus.isEmpty {
                    Text(launchAtLoginStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var vocabularyTab: some View {
        Form {
            Section(L10n.technicalVocabulary) {
                TextField(
                    L10n.recognitionHints,
                    text: $vocabularyHints,
                    prompt: Text("commit, deploy, push, Codex, OpenClaw, Claude, Docker"),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                Text(L10n.recognitionHintsHelp)
                    .font(.caption)
                    .foregroundColor(.secondary)

                // Word replacements
                ForEach($wordReplacements) { $replacement in
                    HStack(spacing: 4) {
                        TextField(L10n.replaceFrom, text: $replacement.from)
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: "arrow.right")
                            .foregroundColor(.secondary)
                            .font(.caption)
                        TextField(L10n.replaceTo, text: $replacement.to)
                            .textFieldStyle(.roundedBorder)
                        Button(role: .destructive) {
                            wordReplacements.removeAll { $0.id == replacement.id }
                            Preferences.wordReplacements = wordReplacements
                        } label: {
                            Image(systemName: "minus.circle").accessibilityLabel(L10n.removeRow)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onChange(of: wordReplacements) { _ in
                    Preferences.wordReplacements = wordReplacements
                }
                HStack {
                    Button(L10n.addReplacement) {
                        wordReplacements.append(WordReplacement(from: "", to: ""))
                        Preferences.wordReplacements = wordReplacements
                    }
                    Button(L10n.resetToDefaults) { confirmVocabularyReset = true }
                }
                Text(L10n.wordReplacementsHelp)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L10n.confirmReplacementReset, isPresented: $confirmVocabularyReset) {
            Button(L10n.resetToDefaults, role: .destructive) {
                wordReplacements = WordReplacement.defaults
                Preferences.wordReplacements = wordReplacements
            }
        }
    }

    // MARK: - Speech model

    private var modelTab: some View {
        Form {
            localWhisperSection
        }
        .formStyle(.grouped)
    }

    private var localWhisperSection: some View {
        Section("Whisper (whisper.cpp)") {
            Text(L10n.localProcessingPrivacy)
                .font(.caption)
                .foregroundColor(.secondary)
            // Status + one-click install
            HStack {
                switch whisperInstaller.status {
                case .installed, .notInstalled:
                    if Preferences.isLocalWhisperReady {
                        Label(L10n.mainLocalReady, systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    } else {
                        Label(L10n.mainLocalNotReady, systemImage: "exclamationmark.circle")
                            .foregroundColor(.secondary)
                    }
                case .installing(let step):
                    ProgressView()
                        .controlSize(.small)
                    Text(step)
                        .font(.caption)
                        .foregroundColor(.secondary)
                case .downloading(let progress):
                    ProgressView(value: progress)
                        .frame(width: 120)
                    Text("\(Int(progress * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                        .font(.caption)
                }
                Spacer()
                switch whisperInstaller.status {
                case .notInstalled, .installed, .failed:
                    if !Preferences.isLocalWhisperReady {
                        Button(L10n.installerInstall) {
                            Task { await whisperInstaller.install() }
                        }
                    }
                case .installing:
                    EmptyView()
                case .downloading:
                    Button(L10n.installerCancel) {
                        whisperInstaller.cancel()
                    }
                }
            }

            if Preferences.isLocalWhisperReady {
                LabeledContent(L10n.model, value: Preferences.currentModel)
            } else {
                Text(L10n.localWhisperInstallHelp).font(.callout).foregroundStyle(.secondary)
            }

            DisclosureGroup(L10n.manualPathConfiguration, isExpanded: $showManualWhisperPaths) {
                LabeledContent(L10n.binary) {
                    HStack(spacing: 8) {
                        Text(pathDisplay(localBinaryPath))
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L10n.choose) { pickBinary() }
                        if !localBinaryPath.isEmpty {
                            Button(L10n.clear) { localBinaryPath = "" }
                        }
                    }
                }
                LabeledContent(L10n.ggmlModel) {
                    HStack(spacing: 8) {
                        Text(pathDisplay(localModelPath))
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L10n.choose) { pickModel() }
                        if !localModelPath.isEmpty {
                            Button(L10n.clear) { localModelPath = "" }
                        }
                    }
                }
            }

        }
    }

    // MARK: - Tab: Post-processing

    private var postProcessingTab: some View {
        Form {
            Section(L10n.llmCleanup) {
                Toggle(L10n.llmCleanupToggle, isOn: $postProcessingEnabled)
                Text(L10n.llmCleanupHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if postProcessingEnabled {
                Section("llama.cpp") {
                    TextField(L10n.llamaCliPath,
                              text: $localLLMBinaryPath,
                              prompt: Text("/opt/homebrew/bin/llama-cli"))
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.ggufModelPath,
                              text: $localLLMModelPath,
                              prompt: Text("~/models/llama-3.1-8b-q4.gguf"))
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.localLLMHelp)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section(L10n.preset) {
                    Picker(L10n.preset, selection: $postProcessingPreset) {
                        ForEach(PostProcessingPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }

                    if postProcessingPreset == .custom {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.customSystemPrompt)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            TextEditor(text: $postProcessingCustomPrompt)
                                .font(.system(size: 12))
                                .frame(minHeight: 80)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                                )
                        }
                    }
                }

                Section(L10n.contextRouting) {
                    Toggle(L10n.contextRoutingToggle, isOn: $contextRoutingEnabled)
                    Text(L10n.contextRoutingHint)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if contextRoutingEnabled {
                        ForEach($contextRules) { $rule in
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 1) {
                                    TextField(L10n.appName, text: $rule.label)
                                        .font(.body)
                                        .textFieldStyle(.plain)
                                    TextField("Bundle ID", text: $rule.bundleID)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .textFieldStyle(.plain)
                                }
                                .frame(width: 160, alignment: .leading)
                                Picker("", selection: $rule.presetRawValue) {
                                    ForEach(PostProcessingPreset.allCases) { preset in
                                        Text(preset.displayName).tag(preset.rawValue)
                                    }
                                }
                                .labelsHidden()
                                if rule.bundleID != "*" {
                                    Button(role: .destructive) {
                                        contextRules.removeAll { $0.id == rule.id }
                                        Preferences.contextRules = contextRules
                                    } label: {
                                        Image(systemName: "minus.circle").accessibilityLabel(L10n.removeRow)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        .onChange(of: contextRules) { _ in
                            Preferences.contextRules = contextRules
                        }
                        HStack(spacing: 8) {
                            Button(L10n.addRule) {
                                let newRule = ContextRule(
                                    bundleID: "com.example.app",
                                    label: L10n.appName,
                                    preset: .cleanup
                                )
                                // Insert before the "*" fallback rule if it exists
                                if let fallbackIdx = contextRules.lastIndex(where: { $0.bundleID == "*" }) {
                                    contextRules.insert(newRule, at: fallbackIdx)
                                } else {
                                    contextRules.append(newRule)
                                }
                                Preferences.contextRules = contextRules
                            }
                            Button(L10n.resetToDefaults) { confirmRuleReset = true }
                                .confirmationDialog(L10n.confirmRuleReset, isPresented: $confirmRuleReset) {
                                    Button(L10n.resetToDefaults, role: .destructive) {
                                        contextRules = ContextRule.defaults
                                        Preferences.contextRules = contextRules
                                    }
                                }
                        }
                        Text(L10n.bundleIDTip)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab: Hotkey

    private var hotkeyTab: some View {
        Form {
            Section(L10n.recordStop) {
                LabeledContent(L10n.shortcut) {
                    HStack(spacing: 8) {
                        HotkeyRecorderView(
                            keyCode: $hotkeyKeyCode,
                            modifiers: $hotkeyModifiers,
                            isDisabled: fnKeyEnabled
                        )
                        Button(L10n.reset) {
                            hotkeyKeyCode = Preferences.Defaults.hotkeyKeyCode
                            hotkeyModifiers = Preferences.Defaults.hotkeyModifiers
                        }
                    }
                }
                .disabled(fnKeyEnabled)

                LabeledContent(L10n.activeShortcut, value: activeShortcut)
                Text(fnKeyEnabled ? L10n.fnActiveHint : L10n.hotkeyActiveHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.fnKeyExperimental) {
                Toggle(L10n.useFnKey, isOn: $fnKeyEnabled)
                    .onChange(of: fnKeyEnabled) { isOn in
                        if isOn {
                            let granted = PermissionsCoordinator().requestInputMonitoring()
                            if !granted {
                                PermissionsCoordinator().openInputMonitoringSettings()
                            }
                        }
                    }

                if fnKeyEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(L10n.fnSystemHint)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                        }
                        Label {
                            Text(L10n.fnPurpose)
                        } icon: {
                            Image(systemName: "lock.shield")
                                .foregroundColor(.secondary)
                        }
                        Button(L10n.openInputMonitoring) {
                            PermissionsCoordinator().openInputMonitoringSettings()
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab: History & Privacy

    private var historyPrivacyTab: some View {
        Form {
            Section(L10n.transcriptHistory) {
                Toggle(L10n.keepLocalHistory, isOn: $historyEnabled)

                Picker(L10n.retention, selection: $historyRetentionDays) {
                    Text(L10n.keepForever).tag(0)
                    Text(L10n.days(1)).tag(1)
                    Text(L10n.days(7)).tag(7)
                    Text(L10n.days(30)).tag(30)
                    Text(L10n.days(90)).tag(90)
                }
                .disabled(!historyEnabled)

                Stepper(
                    "\(L10n.maxEntries) · \(historyMaxEntries)",
                    value: $historyMaxEntries,
                    in: 10...1000,
                    step: 10
                )
                .disabled(!historyEnabled)

                Text(L10n.historyEncryptionHint)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.audioRetention) {
                Picker(L10n.keepRecordings, selection: $audioRetention) {
                    ForEach(AudioRetention.allCases) { r in
                        Text(L10n.audioRetentionName(r)).tag(r)
                    }
                }
                Button(L10n.wipeAllAudio, role: .destructive) { confirmAudioWipe = true }
                    .confirmationDialog(L10n.confirmAudioWipe, isPresented: $confirmAudioWipe) {
                        Button(L10n.wipeAllAudio, role: .destructive) {
                            AudioRetentionSweeper.wipeAll()
                            NotificationCenter.default.post(name: .whisperHotDidWipeAudio, object: nil)
                        }
                    }
            }

            Section(L10n.privacyNotes) {
                VStack(alignment: .leading, spacing: 6) {
                    Label {
                        Text(L10n.localProcessingPrivacy)
                    } icon: {
                        Image(systemName: "desktopcomputer")
                            .foregroundColor(.secondary)
                    }
                    Label {
                        Text(L10n.privacyClipboard)
                    } icon: {
                        Image(systemName: "doc.on.clipboard")
                            .foregroundColor(.secondary)
                    }
                    Label {
                        Text(L10n.privacyFiles)
                    } icon: {
                        Image(systemName: "folder")
                            .foregroundColor(.secondary)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab: Updates

    private var updatesTab: some View {
        Form {
            Section(L10n.sectionVersion) {
                HStack {
                    Text(L10n.currentVersionLabel)
                    Text(updateChecker.currentVersion)
                        .fontWeight(.medium)
                }

                switch updateChecker.status {
                case .idle:
                    EmptyView()
                case .checking:
                    HStack {
                        ProgressView()
                            .controlSize(.small)
                        Text(L10n.checkingUpdates)
                            .foregroundColor(.secondary)
                    }
                case .upToDate(let version):
                    Label(L10n.upToDateMessage(version), systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                case .updateAvailable(let current, let latest, _):
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            L10n.updateAvailableMessage(latest: latest, current: current),
                            systemImage: "arrow.down.circle.fill"
                        )
                        .foregroundColor(.orange)
                        Button(L10n.downloadUpdate) {
                            updateChecker.openDownload()
                        }
                    }
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                        .font(.caption)
                }

                Button(L10n.checkForUpdates) {
                    Task { await updateChecker.check(force: true) }
                }
            }

            Section(L10n.sectionAbout) {
                Text("WhisperHot \(updateChecker.currentVersion)")
                    .font(.headline)
                Text(L10n.aboutAppDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Apache License 2.0")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Helpers

    private func pathDisplay(_ path: String) -> String {
        path.isEmpty ? L10n.notSet : path
    }

    private func refreshLaunchAtLoginState() {
        let actual = LaunchAtLoginController.isEnabled
        if actual != launchAtLoginEnabled {
            suppressLaunchAtLoginChange = true
            launchAtLoginEnabled = actual
        }
        launchAtLoginStatus = LaunchAtLoginController.statusDescription
    }

    // MARK: - File pickers

    private func pickBinary() {
        if let picked = runOpenPanel(
            title: L10n.pickWhisper,
            initial: localBinaryPath
        ) {
            localBinaryPath = picked
        }
    }

    private func pickModel() {
        if let picked = runOpenPanel(
            title: L10n.pickModel,
            initial: localModelPath
        ) {
            localModelPath = picked
        }
    }

    private func runOpenPanel(title: String, initial: String) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if !initial.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: initial).deletingLastPathComponent()
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

struct SpeechLanguagePicker: View {
    @Binding var selection: TranscriptionLanguage

    var body: some View {
        Picker(L10n.speechLanguage, selection: $selection) {
            Text(L10n.automatic).tag(TranscriptionLanguage.auto)
            Text("English").tag(TranscriptionLanguage.en)
            Text("Русский").tag(TranscriptionLanguage.ru)
            Text("Latviski").tag(TranscriptionLanguage.lv)
            Text("Deutsch").tag(TranscriptionLanguage.de)
            Text("Français").tag(TranscriptionLanguage.fr)
            Text("Español").tag(TranscriptionLanguage.es)
            Text("Italiano").tag(TranscriptionLanguage.it)
            Text("Português").tag(TranscriptionLanguage.pt)
            Text("Polski").tag(TranscriptionLanguage.pl)
            Text("Türkçe").tag(TranscriptionLanguage.tr)
            Text("Українська").tag(TranscriptionLanguage.uk)
            Text("日本語").tag(TranscriptionLanguage.ja)
            Text("한국어").tag(TranscriptionLanguage.ko)
            Text("中文").tag(TranscriptionLanguage.zh)
        }
    }
}
