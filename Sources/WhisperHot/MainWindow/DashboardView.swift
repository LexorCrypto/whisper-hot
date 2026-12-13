import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: MainWindowModel
    @AppStorage(Preferences.Key.language) private var language: TranscriptionLanguage = .auto

    private var mode: MenuBarController.InterfaceMode { model.snapshot.mode }
    private var ready: Bool { model.snapshot.localWhisperReady && model.microphoneState == .granted }

    private var heading: String {
        switch mode {
        case .recording: return L10n.mainStatusRecording
        case .transcribing: return L10n.mainStatusTranscribing
        case .idle:
            if !model.snapshot.localWhisperReady { return L10n.mainLocalNotReady }
            return ready ? L10n.mainStatusReady : L10n.microphoneNeeded
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    primaryControl
                    Text(heading)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    if mode == .idle && !ready {
                        Text(model.snapshot.localWhisperReady ? L10n.microphonePurpose : L10n.mainLocalProviderMissingDetail)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if model.snapshot.canCancel {
                        Button(L10n.cancelRecognition, action: model.cancelTranscription)
                            .keyboardShortcut(.cancelAction)
                    } else if mode != .transcribing {
                        Button(action: action.perform) {
                            Text(action.title).fontWeight(.medium)
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                    }
                }
                if let notice = model.snapshot.lastNotice {
                    Label(notice, systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if model.snapshot.canRetryLocally {
                    Button(L10n.retryLocally) { model.retryLastRecording() }
                        .buttonStyle(.borderedProminent)
                }

                VStack(spacing: 0) {
                    row(.hotkey, L10n.shortcut, "keyboard", model.snapshot.hotkeyLabel)
                    Divider().padding(.leading, 32)
                    HStack(spacing: 10) {
                        rowTitle(L10n.speechLanguage, "globe")
                        Spacer()
                        SpeechLanguagePicker(selection: $language)
                            .labelsHidden()
                            .fixedSize()
                            .disabled(mode != .idle)
                    }
                    .frame(minHeight: 40)
                    Divider().padding(.leading, 32)
                    row(.speechModel, L10n.speechModel, "cpu", modelTitle)
                        .help(model.snapshot.providerModel)
                    Divider().padding(.leading, 32)
                    row(.recording, L10n.dictationDestination, "text.cursor", model.destinationLabel)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.09)))

                Button { model.section = .settings(.historyPrivacy) } label: {
                    Label(L10n.onDeviceOnly, systemImage: "lock.shield")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.mainPrivacySettings)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 24)
            .frame(maxWidth: 604)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var modelTitle: String {
        guard model.snapshot.localWhisperReady else { return L10n.modelNotConfigured }
        let name = model.snapshot.providerModel
        return name == "ggml-large-v3-turbo-q8_0.bin" ? "Whisper Large v3 Turbo · Q8" : name
    }

    private var primaryControl: some View {
        ZStack {
            if mode == .recording {
                LiveWave(meter: model.meter)
            } else {
                SignalWave(level: 0.62, phase: 0)
                    .foregroundStyle(Color.accentColor)
            }
            if mode == .transcribing {
                ProgressView().controlSize(.large).accessibilityLabel(heading)
            } else {
                Button(action: action.perform) {
                    let tint = mode == .recording ? Color.red : Color.accentColor
                    Image(systemName: action.icon)
                        .font(.system(size: 33, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 80, height: 80)
                        .background(tint.gradient, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.22)))
                        .padding(9)
                        .background(tint.opacity(0.11), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                .help(action.title)
            }
        }
        .frame(height: 110)
        .frame(maxWidth: 430)
    }

    private var action: (title: String, icon: String, perform: () -> Void) {
        if mode == .recording { return (L10n.stopRecording, "stop.fill", model.startOrStopRecording) }
        if !model.snapshot.localWhisperReady {
            return (L10n.mainConfigureProviders, "arrow.down.to.line", { model.section = .settings(.speechModel) })
        }
        switch model.microphoneState {
        case .denied: return (L10n.mainOpenSystemSettings, "mic.slash", model.openMicrophoneSettings)
        case .notDetermined: return (L10n.mainRequestAccess, "mic", model.requestMicrophoneAccess)
        case .granted: return (L10n.startRecording, "mic.fill", model.startOrStopRecording)
        }
    }

    private func rowTitle(_ title: String, _ symbol: String) -> some View {
        Label {
            Text(title).lineLimit(1)
        } icon: {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(Color.accentColor)
        }
    }

    private func row(_ section: SettingsSection, _ title: String, _ symbol: String, _ value: String) -> some View {
        Button { model.section = .settings(section) } label: {
            HStack(spacing: 8) {
                rowTitle(title, symbol)
                Spacer(minLength: 10)
                Text(value).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

private struct LiveWave: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var meter: IndicatorViewModel

    var body: some View {
        SignalWave(level: meter.level, phase: reduceMotion ? 0 : meter.elapsed * 5)
            .foregroundStyle(.red)
    }
}

private struct SignalWave: View {
    let level: Double
    let phase: Double

    var body: some View {
        Canvas { context, size in
            let count = max(1, Int((size.width / 2 - 60) / 6))
            for i in 0..<count {
                let t = Double(i) / Double(count)
                let envelope = 1 - t
                let pulse = 0.6 + 0.4 * cos(phase + Double(i) * 0.83)
                let height = 3 + 68 * level * pulse * envelope
                let inset = 59 + CGFloat(i * 6)
                context.opacity = 0.12 + 0.78 * envelope
                for center in [size.width / 2 - inset, size.width / 2 + inset] {
                    let rect = CGRect(x: center - 1.75, y: (size.height - height) / 2, width: 3.5, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .foreground)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
