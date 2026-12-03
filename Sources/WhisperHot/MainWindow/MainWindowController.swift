import AppKit
import SwiftUI

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private weak var menuBarController: MenuBarController?
    private var window: NSWindow?
    private var previousApp: NSRunningApplication?
    private var model: MainWindowModel?

    init(menuBarController: MenuBarController) {
        self.menuBarController = menuBarController
        super.init()
    }

    func show() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        } else {
            previousApp = nil
        }

        if window == nil {
            buildWindow()
        }

        model?.setPreviousApplication(previousApp)
        model?.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() {
        guard let menuBarController else { return }

        let model = MainWindowModel(
            menuBarController: menuBarController,
            historyStore: menuBarController.historyStoreForInterface,
            permissions: menuBarController.permissionsCoordinatorForInterface,
            startOrStopRecording: { [weak self] wantsRawOutput in
                self?.performPrimaryRecordingAction(wantsRawOutput: wantsRawOutput)
            }
        )
        self.model = model

        let hostingView = NSHostingView(rootView: MainWindowView(model: model))
        hostingView.frame = NSRect(x: 0, y: 0, width: 960, height: 680)

        let newWindow = NSWindow(
            contentRect: hostingView.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "WhisperHot"
        newWindow.isReleasedWhenClosed = false
        newWindow.contentView = hostingView
        newWindow.center()
        newWindow.setFrameAutosaveName("WhisperHotDashboard")
        newWindow.delegate = self
        self.window = newWindow
    }

    private func performPrimaryRecordingAction(wantsRawOutput: Bool) {
        guard let menuBarController else { return }

        switch menuBarController.interfaceSnapshot().mode {
        case .idle:
            let target = previousApp
            window?.orderOut(nil)
            if let target, target.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                target.activate(options: [])
            }

            // Let AppKit finish focus handoff before MenuBarController snapshots
            // the paste target. Without the small delay, the main window is still
            // frontmost and auto-paste correctly refuses to paste into itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak menuBarController] in
                MainActor.assumeIsolated {
                    menuBarController?.toggleRecordingFromInterface(wantsRawOutput: wantsRawOutput)
                }
            }

        case .recording:
            menuBarController.toggleRecordingFromInterface(wantsRawOutput: wantsRawOutput)

        case .transcribing:
            break
        }
    }
}

@MainActor
final class MainWindowModel: ObservableObject {
    @Published private(set) var snapshot: MenuBarController.InterfaceSnapshot
    @Published private(set) var microphoneState: PermissionsCoordinator.PermissionState
    @Published private(set) var accessibilityGranted: Bool
    @Published private(set) var inputMonitoringState: PermissionsCoordinator.PermissionState

    let historyStore: HistoryStore
    @Published private var previousApplication: NSRunningApplication?
    private weak var menuBarController: MenuBarController?
    private let permissions: PermissionsCoordinator
    private let startOrStopRecordingHandler: (Bool) -> Void

    init(
        menuBarController: MenuBarController,
        historyStore: HistoryStore,
        permissions: PermissionsCoordinator,
        startOrStopRecording: @escaping (Bool) -> Void
    ) {
        self.menuBarController = menuBarController
        self.historyStore = historyStore
        self.permissions = permissions
        self.startOrStopRecordingHandler = startOrStopRecording
        self.snapshot = menuBarController.interfaceSnapshot()
        self.microphoneState = permissions.microphoneState()
        self.accessibilityGranted = permissions.accessibilityGranted()
        self.inputMonitoringState = permissions.inputMonitoringState()
    }

    var firstRecordingReady: Bool {
        microphoneState == .granted && snapshot.localWhisperReady
    }

    func setPreviousApplication(_ app: NSRunningApplication?) {
        previousApplication = app
    }

    var destinationLabel: String {
        if let destination = snapshot.recordingDestination { return destination }
        guard snapshot.autoPasteEnabled, accessibilityGranted,
              let app = previousApplication, !app.isTerminated, let name = app.localizedName else {
            return L10n.indicatorClipboardTarget
        }
        return L10n.targetIfFocused(name)
    }

    func retryLastRecording() {
        menuBarController?.retryLastRecordingFromInterface()
        refresh()
    }

    func refresh() {
        if let menuBarController {
            let next = menuBarController.interfaceSnapshot()
            if next != snapshot {
                snapshot = next
            }
        }

        let nextMic = permissions.microphoneState()
        if nextMic != microphoneState {
            microphoneState = nextMic
        }

        let nextAccessibility = permissions.accessibilityGranted()
        if nextAccessibility != accessibilityGranted {
            accessibilityGranted = nextAccessibility
        }

        let nextInputMonitoring = permissions.inputMonitoringState()
        if nextInputMonitoring != inputMonitoringState {
            inputMonitoringState = nextInputMonitoring
        }
    }

    func startOrStopRecording(wantsRawOutput: Bool = false) {
        startOrStopRecordingHandler(wantsRawOutput)
    }

    func requestMicrophoneAccess() {
        Task { @MainActor in
            _ = await permissions.requestMicrophone()
            refresh()
        }
    }

    func openMicrophoneSettings() {
        permissions.openMicrophoneSettings()
    }

    func openAccessibilitySettings() {
        permissions.promptAccessibility()
        permissions.openAccessibilitySettings()
        refresh()
    }

    func openInputMonitoringSettings() {
        _ = permissions.requestInputMonitoring()
        permissions.openInputMonitoringSettings()
        refresh()
    }

    struct ProviderSetupStatus: Equatable {
        let title: String
        let detail: String
        let systemImage: String
        let isReady: Bool
    }

    var providerSetupStatus: ProviderSetupStatus {
        if snapshot.localWhisperReady {
            return ProviderSetupStatus(title: L10n.mainLocalReady,
                                       detail: snapshot.providerModel,
                                       systemImage: "checkmark.circle.fill",
                                       isReady: true)
        }
        return ProviderSetupStatus(title: L10n.mainLocalNotReady,
                                   detail: L10n.mainLocalProviderMissingDetail,
                                   systemImage: "exclamationmark.circle",
                                   isReady: false)
    }

}

private struct MainWindowView: View {
    @StateObject private var model: MainWindowModel
    @State private var selectedSection: MainSection = .dashboard

    init(model: MainWindowModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedSection) {
                Section(L10n.mainGroupOverview) {
                    sidebarRow(.dashboard)
                }

                Section(L10n.mainGroupSettings) {
                    sidebarRow(.recording)
                    sidebarRow(.providers)
                    sidebarRow(.postProcessing)
                    sidebarRow(.hotkey)
                    sidebarRow(.historyPrivacy)
                    sidebarRow(.updates)
                }

                Section(L10n.mainGroupData) {
                    sidebarRow(.transcriptHistory)
                    sidebarRow(.setup)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
        } detail: {
            detailView
        }
        .frame(minWidth: 700, idealWidth: 960, minHeight: 480, idealHeight: 680)
        .onAppear { model.refresh() }
        .onReceive(Timer.publish(every: 0.75, on: .main, in: .common).autoconnect()) { _ in
            model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            model.refresh()
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selectedSection {
        case .dashboard:
            DashboardView(
                model: model,
                navigateTo: { selectedSection = $0 }
            )
        case .recording:
            SettingsView(embeddedSection: .recording)
        case .providers:
            SettingsView(embeddedSection: .providers)
        case .postProcessing:
            SettingsView(embeddedSection: .postProcessing)
        case .hotkey:
            SettingsView(embeddedSection: .hotkey)
        case .historyPrivacy:
            SettingsView(embeddedSection: .historyPrivacy)
        case .updates:
            SettingsView(embeddedSection: .updates)
        case .transcriptHistory:
            TranscriptHistoryView(store: model.historyStore)
        case .setup:
            ScrollView {
                SetupView(
                    model: model,
                    openProviders: { selectedSection = .providers }
                )
            }
        }
    }

    private func sidebarRow(_ section: MainSection) -> some View {
        Label(section.title, systemImage: section.icon)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(section.title)
            .tag(section)
    }
}

private enum MainSection: String, Identifiable {
    case dashboard
    case recording
    case providers
    case postProcessing
    case hotkey
    case historyPrivacy
    case updates
    case transcriptHistory
    case setup

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return L10n.mainDashboard
        case .recording: return L10n.recording
        case .providers: return L10n.speechModel
        case .postProcessing: return L10n.postProcessing
        case .hotkey: return L10n.hotkey
        case .historyPrivacy: return L10n.mainPrivacySettings
        case .updates: return L10n.sectionUpdates
        case .transcriptHistory: return L10n.history
        case .setup: return L10n.mainSetup
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "rectangle.grid.2x2.fill"
        case .recording: return SettingsSection.recording.icon
        case .providers: return SettingsSection.providers.icon
        case .postProcessing: return SettingsSection.postProcessing.icon
        case .hotkey: return SettingsSection.hotkey.icon
        case .historyPrivacy: return SettingsSection.historyPrivacy.icon
        case .updates: return SettingsSection.updates.icon
        case .transcriptHistory: return "clock.arrow.circlepath"
        case .setup: return "checklist.checked"
        }
    }
}

private struct DashboardView: View {
    @ObservedObject var model: MainWindowModel
    let navigateTo: (MainSection) -> Void

    private var needsModel: Bool { !model.snapshot.localWhisperReady }
    private var needsMic: Bool { model.microphoneState != .granted }

    private var heading: String {
        switch model.snapshot.mode {
        case .recording: return L10n.mainStatusRecording
        case .transcribing: return L10n.mainStatusTranscribing
        case .idle:
            if needsModel { return L10n.mainLocalNotReady }
            return needsMic ? L10n.microphoneNeeded : L10n.mainStatusReady
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(L10n.onDeviceOnly, systemImage: "lock.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(heading)
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if model.snapshot.mode == .idle {
                        if needsModel {
                            Text(L10n.mainLocalProviderMissingDetail).foregroundStyle(.secondary)
                        } else if needsMic {
                            Text(L10n.microphonePurpose).foregroundStyle(.secondary)
                        }
                    }
                }
                primaryAction

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    LabeledContent(L10n.speechModel, value: needsModel ? L10n.modelNotConfigured : model.snapshot.providerModel)
                    LabeledContent(L10n.shortcut, value: model.snapshot.hotkeyLabel)
                    LabeledContent(L10n.dictationDestination, value: model.destinationLabel)
                }
                .font(.body)
                .accessibilityElement(children: .contain)

                if model.snapshot.lastNotice != nil || model.snapshot.canRetryLocally {
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        if let notice = model.snapshot.lastNotice {
                            Label {
                                Text(notice).fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                        }
                        if model.snapshot.canRetryLocally {
                            Button(L10n.retryLocally) { model.retryLastRecording() }
                        }
                    }
                }
            }
            .padding(30)
            .frame(maxWidth: 690, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(L10n.mainDashboard)
    }

    @ViewBuilder
    private var primaryAction: some View {
        if model.snapshot.mode == .transcribing {
            ProgressView()
                .controlSize(.regular)
                .accessibilityLabel(L10n.mainStatusTranscribing)
        } else {
            let action = primaryButton
            Button(action.title, systemImage: action.icon, action: action.perform)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var primaryButton: (title: String, icon: String, perform: () -> Void) {
        if model.snapshot.mode == .recording {
            return (L10n.stopRecording, "stop.fill", { model.startOrStopRecording() })
        }
        if needsModel {
            return (L10n.mainConfigureProviders, "waveform", { navigateTo(.providers) })
        }
        switch model.microphoneState {
        case .denied:
            return (L10n.mainOpenSystemSettings, "mic.slash", model.openMicrophoneSettings)
        case .notDetermined:
            return (L10n.mainRequestAccess, "mic", model.requestMicrophoneAccess)
        case .granted:
            return (L10n.startRecording, "mic.fill", { model.startOrStopRecording() })
        }
    }
}

private struct SetupView: View {
    @ObservedObject var model: MainWindowModel
    let openProviders: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: model.firstRecordingReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(model.firstRecordingReady ? .green : .orange)
                    .font(.title2)
                Text(model.firstRecordingReady ? L10n.mainFirstRunReady : L10n.mainFirstRunNeedsAttention)
                    .font(.title3.weight(.semibold))
            }

            Divider()

            PermissionRow(
                title: L10n.mainMicPermission,
                systemImage: "mic.fill",
                status: permissionLabel(model.microphoneState),
                isGranted: model.microphoneState == .granted,
                actionTitle: model.microphoneState == .notDetermined ? L10n.mainRequestAccess : L10n.mainOpenSystemSettings,
                action: {
                    if model.microphoneState == .notDetermined {
                        model.requestMicrophoneAccess()
                    } else {
                        model.openMicrophoneSettings()
                    }
                }
            )

            SetupStatusRow(
                title: model.providerSetupStatus.title,
                systemImage: model.providerSetupStatus.systemImage,
                status: model.providerSetupStatus.detail,
                isReady: model.providerSetupStatus.isReady,
                actionTitle: L10n.mainOpenProviders,
                action: openProviders
            )

            PermissionRow(
                title: L10n.mainAccessibilityPermission,
                systemImage: "cursorarrow.motionlines",
                status: model.accessibilityGranted ? L10n.mainGranted : L10n.mainNotGranted,
                isGranted: model.accessibilityGranted,
                actionTitle: L10n.mainOpenSystemSettings,
                action: { model.openAccessibilitySettings() }
            )

            PermissionRow(
                title: L10n.mainInputMonitoringPermission,
                systemImage: "keyboard",
                status: permissionLabel(model.inputMonitoringState),
                isGranted: model.inputMonitoringState == .granted,
                actionTitle: L10n.mainOpenSystemSettings,
                action: { model.openInputMonitoringSettings() }
            )

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 720, maxHeight: .infinity, alignment: .topLeading)
    }

    private func permissionLabel(_ state: PermissionsCoordinator.PermissionState) -> String {
        switch state {
        case .granted: return L10n.mainGranted
        case .denied: return L10n.mainDenied
        case .notDetermined: return L10n.mainNotRequested
        }
    }
}

private struct SetupStatusRow: View {
    let title: String
    let systemImage: String
    let status: String
    let isReady: Bool
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundColor(isReady ? .green : .orange)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if isReady {
                ReadinessPill()
            } else {
                Button(actionTitle, action: action)
                    .accessibilityLabel(actionTitle)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct PermissionRow: View {
    let title: String
    let systemImage: String
    let status: String
    let isGranted: Bool
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundColor(isGranted ? .green : .orange)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if isGranted {
                ReadinessPill()
            } else {
                Button(actionTitle, action: action)
                    .accessibilityLabel(actionTitle)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct ReadinessPill: View {
    var body: some View {
        Label(L10n.mainReadyPill, systemImage: "checkmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundColor(.green)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.green.opacity(0.12), in: Capsule())
            .accessibilityLabel(L10n.mainReadyPill)
    }
}
