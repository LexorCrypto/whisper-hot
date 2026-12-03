import AppKit

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let hasShownKey = "WhisperHot.hasShownOnboarding"

    private let openLocalModelSetup: () -> Void
    private let permissions: PermissionsCoordinator
    private var window: NSWindow?
    private var previousApp: NSRunningApplication?

    private var micStatusLabel: NSTextField?
    private var micActionButton: NSButton?
    private var axStatusLabel: NSTextField?
    private var axActionButton: NSButton?

    private var modelStatusLabel: NSTextField?
    private var modelSetupButton: NSButton?
    private var refreshTimer: Timer?

    init(permissions: PermissionsCoordinator, openLocalModelSetup: @escaping () -> Void) {
        self.permissions = permissions
        self.openLocalModelSetup = openLocalModelSetup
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

        refreshStates()
        startRefreshTimer()

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Window construction

    private func buildWindow() {
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = L10n.onboardingTitle
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.delegate = self

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 540, height: 400))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: L10n.onboardingTitle)
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.frame = NSRect(x: 24, y: 350, width: 492, height: 24)
        content.addSubview(titleLabel)

        let subtitleLabel = NSTextField(
            labelWithString: L10n.localProcessingPrivacy
        )
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.frame = NSRect(x: 24, y: 322, width: 492, height: 20)
        content.addSubview(subtitleLabel)

        // Microphone row
        let micTitle = NSTextField(labelWithString: L10n.mainMicPermission)
        micTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        micTitle.frame = NSRect(x: 24, y: 272, width: 200, height: 20)
        content.addSubview(micTitle)

        let micDescription = NSTextField(
            labelWithString: L10n.microphonePurpose
        )
        micDescription.font = .systemFont(ofSize: 12)
        micDescription.textColor = .secondaryLabelColor
        micDescription.frame = NSRect(x: 24, y: 250, width: 492, height: 18)
        content.addSubview(micDescription)

        let micStatus = NSTextField(labelWithString: "…")
        micStatus.font = .systemFont(ofSize: 12)
        micStatus.frame = NSRect(x: 24, y: 222, width: 320, height: 20)
        content.addSubview(micStatus)
        self.micStatusLabel = micStatus

        let micButton = NSButton(
            title: L10n.mainRequestAccess,
            target: self,
            action: #selector(handleMicAction)
        )
        micButton.bezelStyle = .rounded
        micButton.frame = NSRect(x: 370, y: 218, width: 146, height: 28)
        content.addSubview(micButton)
        self.micActionButton = micButton

        // Accessibility row
        let axTitle = NSTextField(labelWithString: L10n.mainAccessibilityPermission)
        axTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        axTitle.frame = NSRect(x: 24, y: 170, width: 200, height: 20)
        content.addSubview(axTitle)

        let axDescription = NSTextField(
            labelWithString: L10n.accessibilityPurpose
        )
        axDescription.font = .systemFont(ofSize: 12)
        axDescription.textColor = .secondaryLabelColor
        axDescription.frame = NSRect(x: 24, y: 148, width: 492, height: 18)
        content.addSubview(axDescription)

        let axStatus = NSTextField(labelWithString: "…")
        axStatus.font = .systemFont(ofSize: 12)
        axStatus.frame = NSRect(x: 24, y: 120, width: 320, height: 20)
        content.addSubview(axStatus)
        self.axStatusLabel = axStatus

        let axButton = NSButton(
            title: L10n.mainOpenSettings,
            target: self,
            action: #selector(handleAccessibilityAction)
        )
        axButton.bezelStyle = .rounded
        axButton.frame = NSRect(x: 370, y: 116, width: 146, height: 28)
        content.addSubview(axButton)
        self.axActionButton = axButton

        let modelStatus = NSTextField(labelWithString: "")
        modelStatus.font = .systemFont(ofSize: 13)
        modelStatus.frame = NSRect(x: 24, y: 67, width: 320, height: 20)
        content.addSubview(modelStatus)
        modelStatusLabel = modelStatus

        let setupButton = NSButton(title: L10n.mainConfigureProviders, target: self, action: #selector(handleModelSetup))
        setupButton.bezelStyle = .rounded
        setupButton.frame = NSRect(x: 345, y: 63, width: 171, height: 28)
        content.addSubview(setupButton)
        modelSetupButton = setupButton

        let closeButton = NSButton(
            title: L10n.mainReadyPill,
            target: self,
            action: #selector(closeOnboarding)
        )
        closeButton.bezelStyle = .rounded
        closeButton.frame = NSRect(x: 436, y: 12, width: 80, height: 28)
        content.addSubview(closeButton)

        self.window = newWindow
    }

    // MARK: - State refresh

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshStates()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshStates() {
        let modelReady = Preferences.isLocalWhisperReady
        modelStatusLabel?.stringValue = modelReady ? L10n.mainLocalReady : L10n.mainLocalNotReady
        modelStatusLabel?.textColor = modelReady ? .systemGreen : .labelColor
        modelSetupButton?.isHidden = modelReady

        let micState = permissions.microphoneState()
        switch micState {
        case .granted:
            micStatusLabel?.stringValue = L10n.mainGranted
            micStatusLabel?.textColor = .systemGreen
            micActionButton?.title = L10n.mainGranted
            micActionButton?.isEnabled = false
        case .denied:
            micStatusLabel?.stringValue = L10n.mainDenied
            micStatusLabel?.textColor = .systemRed
            micActionButton?.title = L10n.mainOpenSettings
            micActionButton?.isEnabled = true
        case .notDetermined:
            micStatusLabel?.stringValue = L10n.mainNotRequested
            micStatusLabel?.textColor = .secondaryLabelColor
            micActionButton?.title = L10n.mainRequestAccess
            micActionButton?.isEnabled = true
        }

        let axGranted = permissions.accessibilityGranted()
        if axGranted {
            axStatusLabel?.stringValue = L10n.mainGranted
            axStatusLabel?.textColor = .systemGreen
            axActionButton?.title = L10n.mainGranted
            axActionButton?.isEnabled = false
        } else {
            axStatusLabel?.stringValue = L10n.mainNotGranted
            axStatusLabel?.textColor = .systemOrange
            axActionButton?.title = L10n.mainOpenSettings
            axActionButton?.isEnabled = true
        }
    }

    // MARK: - Actions

    @objc private func handleMicAction() {
        switch permissions.microphoneState() {
        case .notDetermined:
            Task { @MainActor in
                _ = await self.permissions.requestMicrophone()
                self.refreshStates()
            }
        case .denied, .granted:
            // Handing off to System Settings. Drop previousApp so windowWillClose
            // does not yank focus out of Settings later.
            previousApp = nil
            permissions.openMicrophoneSettings()
        }
    }

    @objc private func handleAccessibilityAction() {
        // First call triggers the system prompt (once per session). We always
        // also open the System Settings pane so the user has a direct path.
        // Drop previousApp for the same reason as the mic handler.
        previousApp = nil
        permissions.promptAccessibility()
        permissions.openAccessibilitySettings()
    }

    @objc private func handleModelSetup() {
        previousApp = nil
        window?.close()
        openLocalModelSetup()
    }

    @objc private func closeOnboarding() {
        window?.close()
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        refreshTimer?.invalidate()
        refreshTimer = nil
        UserDefaults.standard.set(true, forKey: Self.hasShownKey)

        // Only restore the previously-focused app if WhisperHot is still the
        // frontmost application at close time. If the user has since moved
        // focus elsewhere (e.g. System Settings, the active paste target),
        // leave them where they are.
        let ourPID = ProcessInfo.processInfo.processIdentifier
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == ourPID {
            previousApp?.activate(options: [])
        }
        previousApp = nil
    }
}
