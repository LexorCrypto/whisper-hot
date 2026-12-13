import AppKit
import SwiftUI

extension Notification.Name {
    static let whisperHotHistoryWillShow = Notification.Name("WhisperHot.historyWillShow")
}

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

    func show(_ section: MainSection = .dashboard) {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        } else if window?.isVisible != true {
            previousApp = nil
        }

        if window == nil {
            buildWindow()
        }

        model?.section = section
        model?.setPreviousApplication(previousApp)
        if section == .history {
            NotificationCenter.default.post(name: .whisperHotHistoryWillShow, object: nil)
        }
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
            startOrStopRecording: { [weak self] in
                self?.performPrimaryRecordingAction()
            }
        )
        self.model = model
        menuBarController.onStatusChanged = { [weak self] in
            // Let the recorder finish its state transition before publishing.
            DispatchQueue.main.async {
                guard self?.window?.isVisible == true else { return }
                self?.model?.refresh()
            }
        }

        let hostingView = NSHostingView(rootView: MainWindowView(model: model))
        hostingView.frame = NSRect(x: 0, y: 0, width: 840, height: 560)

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

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .whisperHotSettingsWillClose, object: nil)
        if NSApp.isActive { previousApp?.activate(options: []) }
        previousApp = nil
    }

    private func performPrimaryRecordingAction() {
        guard let menuBarController else { return }

        switch menuBarController.interfaceSnapshot().mode {
        case .idle:
            let target = previousApp
            guard let target, !target.isTerminated,
                  target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                menuBarController.toggleRecordingFromInterface(expectedMode: .idle)
                return
            }
            window?.orderOut(nil)
            if !target.isActive {
                target.activate(options: [])
            }

            // Let AppKit finish focus handoff before MenuBarController snapshots
            // the paste target. Without the small delay, the main window is still
            // frontmost and auto-paste correctly refuses to paste into itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak menuBarController] in
                MainActor.assumeIsolated {
                    menuBarController?.toggleRecordingFromInterface(expectedMode: .idle, target: target)
                }
            }

        case .recording:
            menuBarController.toggleRecordingFromInterface(expectedMode: .recording)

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

    @Published var section: MainSection = .dashboard
    let whisperInstaller = WhisperInstaller()
    let updateChecker = UpdateChecker()
    let meter: IndicatorViewModel
    let historyStore: HistoryStore
    @Published private var previousApplication: NSRunningApplication?
    private weak var menuBarController: MenuBarController?
    private let permissions: PermissionsCoordinator
    private let startOrStopRecordingHandler: () -> Void

    init(
        menuBarController: MenuBarController,
        historyStore: HistoryStore,
        permissions: PermissionsCoordinator,
        startOrStopRecording: @escaping () -> Void
    ) {
        self.menuBarController = menuBarController
        self.meter = menuBarController.meter
        self.historyStore = historyStore
        self.permissions = permissions
        self.startOrStopRecordingHandler = startOrStopRecording
        self.snapshot = menuBarController.interfaceSnapshot()
        self.microphoneState = permissions.microphoneState()
        self.accessibilityGranted = permissions.accessibilityGranted()
        self.inputMonitoringState = permissions.inputMonitoringState()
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

    func cancelTranscription() { menuBarController?.cancelTranscription() }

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

    func startOrStopRecording() {
        startOrStopRecordingHandler()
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

}

enum MainSection: Hashable {
    case dashboard
    case history
    case permissions
    case settings(SettingsSection)

    var title: String {
        switch self {
        case .dashboard: return L10n.mainDashboard
        case .history: return L10n.history
        case .permissions: return L10n.mainSetup
        case .settings(let section): return section.label
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "waveform"
        case .history: return "clock.arrow.circlepath"
        case .permissions: return "checkmark.shield"
        case .settings(let section): return section.icon
        }
    }
}

private struct MainWindowView: View {
    @ObservedObject var model: MainWindowModel
    @AppStorage(Preferences.Key.appLanguage) private var language: AppLanguage = .ru

    var body: some View {
        NavigationSplitView {
            List(selection: $model.section) {
                sidebarRow(.dashboard)
                sidebarRow(.history)
                Section(L10n.mainGroupSettings) {
                    sidebarRow(.settings(.recording))
                    sidebarRow(.settings(.speechModel))
                    sidebarRow(.settings(.vocabulary))
                    sidebarRow(.settings(.postProcessing))
                    sidebarRow(.settings(.hotkey))
                }
                Section(L10n.mainGroupData) {
                    sidebarRow(.settings(.historyPrivacy))
                    sidebarRow(.permissions)
                    sidebarRow(.settings(.updates))
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            detailView
                .navigationTitle(model.section.title)
                .environment(\.locale, Locale(identifier: language.rawValue))
        }
        .frame(minWidth: 700, idealWidth: 840, minHeight: 480, idealHeight: 560)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
        .onChange(of: model.section) { _ in model.refresh() }
    }

    @ViewBuilder
    private var detailView: some View {
        switch model.section {
        case .dashboard:
            DashboardView(model: model)
        case .settings(let section):
            SettingsView(section: section, whisperInstaller: model.whisperInstaller,
                         updateChecker: model.updateChecker, activeShortcut: model.snapshot.hotkeyLabel)
        case .history:
            TranscriptHistoryView(store: model.historyStore)
        case .permissions:
            PermissionsView(model: model)
        }
    }

    private func sidebarRow(_ section: MainSection) -> some View {
        Label(section.title, systemImage: section.icon)
            .tag(section)
    }
}

private struct PermissionsView: View {
    @ObservedObject var model: MainWindowModel

    var body: some View {
        Form {
            Section(L10n.mainDashboard) {
                permission(L10n.mainMicPermission, "mic", L10n.microphonePurpose,
                           granted: model.microphoneState == .granted,
                           request: model.microphoneState == .notDetermined) {
                    if model.microphoneState == .notDetermined { model.requestMicrophoneAccess() }
                    else { model.openMicrophoneSettings() }
                }
            }
            Section(L10n.optionalFeatures) {
                permission(L10n.mainAccessibilityPermission, "cursorarrow.motionlines",
                           L10n.accessibilityPurpose, granted: model.accessibilityGranted,
                           action: model.openAccessibilitySettings)
                permission(L10n.mainInputMonitoringPermission, "keyboard", L10n.fnPurpose,
                           granted: model.inputMonitoringState == .granted,
                           action: model.openInputMonitoringSettings)
            }
        }
        .formStyle(.grouped)
    }

    private func permission(_ title: String, _ symbol: String, _ detail: String,
                            granted: Bool, request: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Label(L10n.mainGranted, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(request ? L10n.mainRequestAccess : L10n.mainOpenSettings, action: action)
            }
        }
        .padding(.vertical, 6)
    }
}
