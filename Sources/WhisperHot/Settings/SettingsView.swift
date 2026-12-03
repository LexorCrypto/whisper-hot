import AppKit
import ServiceManagement
import SwiftUI

extension Notification.Name {
    /// Refresh reused settings content when its window reopens.
    static let whisperHotSettingsWillShow = Notification.Name("WhisperHot.settingsWillShow")
    /// Posted after WhisperHot saves or deletes one of its Keychain entries
    /// so readiness UI can refresh without polling secrets.
    static let whisperHotKeychainDidChange = Notification.Name("WhisperHot.keychainDidChange")
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case recording
    case providers
    case postProcessing
    case hotkey
    case historyPrivacy
    case updates

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recording: return L10n.recording
        case .providers: return L10n.speechModel
        case .postProcessing: return L10n.postProcessing
        case .hotkey: return L10n.hotkey
        case .historyPrivacy: return L10n.historyPrivacy
        case .updates: return L10n.sectionUpdates
        }
    }

    var icon: String {
        switch self {
        case .recording: return "mic.fill"
        case .providers: return "waveform"
        case .postProcessing: return "wand.and.stars"
        case .hotkey: return "keyboard"
        case .historyPrivacy: return "lock.shield"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

struct SettingsView: View {
    private let embeddedSection: SettingsSection?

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
    @StateObject private var whisperInstaller = WhisperInstaller()
    @AppStorage(Preferences.Key.vocabularyHints) private var vocabularyHints: String = ""
    @State private var wordReplacements: [WordReplacement] = Preferences.wordReplacements
    @State private var showManualWhisperPaths = !Preferences.localWhisperBinaryPath.isEmpty || !Preferences.localWhisperModelPath.isEmpty
    @StateObject private var updateChecker = UpdateChecker()

    @State private var selectedSection: SettingsSection = .recording

    init(embeddedSection: SettingsSection? = nil) {
        self.embeddedSection = embeddedSection
        _selectedSection = State(initialValue: embeddedSection ?? (Preferences.isLocalWhisperReady ? .recording : .providers))
    }

    // MARK: - Body

    var body: some View {
        Group {
            if let embeddedSection {
                ScrollView {
                    detailContent(for: embeddedSection)
                        .padding(24)
                        .frame(maxWidth: 760, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                NavigationSplitView {
                    List(SettingsSection.allCases, selection: $selectedSection) { section in
                        Label(section.label, systemImage: section.icon)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(section.label)
                            .tag(section)
                    }
                    .listStyle(.sidebar)
                    .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
                } detail: {
                    ScrollView {
                        detailContent(for: selectedSection)
                            .padding()
                    }
                }
                .frame(minWidth: 700, idealWidth: 740, maxWidth: 900,
                       minHeight: 480, idealHeight: 600, maxHeight: 900)
            }
        }
        .onAppear {
            contextRules = Preferences.contextRules
            refreshLaunchAtLoginState()
        }
        .onReceive(NotificationCenter.default.publisher(for: .whisperHotSettingsWillShow)) { _ in
            if embeddedSection == nil, !Preferences.isLocalWhisperReady { selectedSection = .providers }
            contextRules = Preferences.contextRules
            refreshLaunchAtLoginState()
        }
    }

    @ViewBuilder
    private func detailContent(for section: SettingsSection) -> some View {
        switch section {
        case .recording: recordingTab
        case .providers: providersTab
        case .postProcessing: postProcessingTab
        case .hotkey: hotkeyTab
        case .historyPrivacy: historyPrivacyTab
        case .updates: updatesTab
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
                Picker(L10n.language, selection: $language) {
                    Text("Auto detect").tag(TranscriptionLanguage.auto)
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
                        TextField("от", text: $replacement.from)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 120)
                        Image(systemName: "arrow.right")
                            .foregroundColor(.secondary)
                            .font(.caption)
                        TextField("на", text: $replacement.to)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 120)
                        Button(role: .destructive) {
                            wordReplacements.removeAll { $0.id == replacement.id }
                            Preferences.wordReplacements = wordReplacements
                        } label: {
                            Image(systemName: "minus.circle")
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
                    Button(L10n.resetToDefaults) {
                        wordReplacements = WordReplacement.defaults
                        Preferences.wordReplacements = wordReplacements
                    }
                }
                Text(L10n.wordReplacementsHelp)
                    .font(.caption)
                    .foregroundColor(.secondary)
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
                Text(launchAtLoginStatus)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab: Providers

    private var providersTab: some View {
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
                case .installing, .downloading:
                    Button(L10n.installerCancel) {
                        whisperInstaller.cancel()
                    }
                }
            }

            // Manual path overrides (advanced)
            Toggle(L10n.manualPathConfiguration, isOn: $showManualWhisperPaths)
                .font(.caption)

            if showManualWhisperPaths {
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

            Text(L10n.localWhisperInstallHelp)
                .font(.caption)
                .foregroundColor(.secondary)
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
            }

            Section(L10n.preset) {
                Picker(L10n.preset, selection: $postProcessingPreset) {
                    ForEach(PostProcessingPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .disabled(!postProcessingEnabled)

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
                            .disabled(!postProcessingEnabled)
                    }
                }
            }

            Section(L10n.contextRouting) {
                Toggle(L10n.contextRoutingToggle, isOn: $contextRoutingEnabled)
                    .disabled(!postProcessingEnabled)
                Text(L10n.contextRoutingHint)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if contextRoutingEnabled && postProcessingEnabled {
                    ForEach($contextRules) { $rule in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                TextField("Label", text: $rule.label)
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
                                    Image(systemName: "minus.circle")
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
                                label: "New App",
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
                        Button(L10n.resetToDefaults) {
                            contextRules = ContextRule.defaults
                            Preferences.contextRules = contextRules
                        }
                    }
                    Text(L10n.bundleIDTip)
                        .font(.caption)
                        .foregroundColor(.secondary)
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

                Text(fnKeyEnabled
                     ? "The Fn (🌐) transport is active — the combo above is disabled. Turn off the Fn toggle below to use a regular key combo."
                     : "Click the field and press a new combo. Requires at least one modifier (⌘/⌥/⌃/⇧). Press ⎋ to cancel.")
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
                            Text("macOS reserves Fn for Dictation / Show Emoji / Change Input Source. Open System Settings → Keyboard → \"Press 🌐 key to → Do Nothing\" to avoid duplicate actions.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                        }
                        Label {
                            Text("Requires Input Monitoring permission. WhisperHot will need to be relaunched once after you grant it.")
                        } icon: {
                            Image(systemName: "lock.shield")
                                .foregroundColor(.secondary)
                        }
                        Button("Open Input Monitoring settings") {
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
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .disabled(!historyEnabled)

                Stepper(
                    "Max entries: \(historyMaxEntries)",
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
                Button(L10n.wipeAllAudio) {
                    AudioRetentionSweeper.wipeAll()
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
        path.isEmpty ? "not set" : path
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
            title: "Select whisper.cpp executable",
            initial: localBinaryPath,
            filesOnly: true
        ) {
            localBinaryPath = picked
        }
    }

    private func pickModel() {
        if let picked = runOpenPanel(
            title: "Select GGML model file",
            initial: localModelPath,
            filesOnly: true
        ) {
            localModelPath = picked
        }
    }

    private func runOpenPanel(title: String, initial: String, filesOnly: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = filesOnly
        panel.canChooseDirectories = !filesOnly
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if !initial.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: initial).deletingLastPathComponent()
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
