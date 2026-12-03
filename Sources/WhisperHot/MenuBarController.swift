import AppKit
import ApplicationServices

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    enum InterfaceMode: Equatable {
        case idle
        case recording
        case transcribing
    }

    struct InterfaceSnapshot: Equatable {
        let mode: InterfaceMode
        let providerName: String
        let providerModel: String
        let hotkeyLabel: String
        let postProcessingEnabled: Bool
        let postProcessingProviderName: String
        let postProcessingPresetName: String
        let contextRoutingEnabled: Bool
        let historyEnabled: Bool
        let localWhisperReady: Bool
        let autoOfflineOnTimeout: Bool
        let autoPasteEnabled: Bool

        var statusTitle: String {
            switch mode {
            case .idle:
                return L10n.mainStatusReady
            case .recording:
                return L10n.mainStatusRecording
            case .transcribing:
                return L10n.mainStatusTranscribing
            }
        }

        var primaryActionTitle: String {
            switch mode {
            case .idle:
                return L10n.startRecording
            case .recording:
                return L10n.stopRecording
            case .transcribing:
                return L10n.transcribing
            }
        }

        var primaryActionIcon: String {
            switch mode {
            case .idle:
                return "mic.fill"
            case .recording:
                return "stop.fill"
            case .transcribing:
                return "hourglass"
            }
        }
    }

    private enum RecorderState {
        case idle
        case recording
        case transcribing
    }

    private let statusItem: NSStatusItem
    private let settingsWindowController = SettingsWindowController()
    private let audioRecorder = AudioRecorder()
    private let hotkeyManager = HotkeyManager()
    private let fnKeyMonitor = FnKeyMonitor()
    private let pasteService = PasteService()
    private let soundPlayer = SoundPlayer()
    private let permissionsCoordinator = PermissionsCoordinator()
    private let historyStore = HistoryStore()
    private lazy var onboardingWindowController = OnboardingWindowController(
        permissions: permissionsCoordinator
    )
    private lazy var historyWindowController = HistoryWindowController(store: historyStore)
    private lazy var indicatorController = IndicatorController(
        rmsProvider: { [audioRecorder] in audioRecorder.currentRMS }
    )
    var openMainWindowHandler: (() -> Void)?

    /// The concrete TranscriptionService is chosen at transcription time
    /// based on `Preferences.provider`, so switching providers in Settings
    /// takes effect on the very next recording without any restart.
    private var recordMenuItem: NSMenuItem?
    /// Top-of-menu disabled status row. Attributed title so we can render
    /// provider + model + hotkey on two lines in a smaller gray font.
    private var headerMenuItem: NSMenuItem?
    /// Submenu with one entry per TranscriptionProvider. We mutate
    /// `.state` on each entry (checkmark) when the active provider
    /// changes, so the user sees the current choice at a glance.
    private var providerSubmenu: NSMenu?
    private var autoOfflineOnTimeoutMenuItem: NSMenuItem?
    private var retryMenuItem: NSMenuItem?
    private var deleteFailedMenuItem: NSMenuItem?
    private var lastFailedRecording: FailedDictation?
    private var recordingBeganOnDeviceOnly = false
    private var preparationID: UUID?
    private var state: RecorderState = .idle {
        didSet {
            guard oldValue != state else { return }
            NSLog("WhisperHot: state \(oldValue) → \(state)")
        }
    }
    private var isStartingRecording = false
    /// The app that was frontmost when recording started. Used by PasteService
    /// to verify the paste target is still focused when the transcription
    /// completes. Nil means "no valid target" (e.g., WhisperHot was frontmost).
    private var recordingTarget: NSRunningApplication?

    /// The WAV file the current recording is producing. Captured so
    /// finishTranscription can delete it per the audio retention policy.
    private var currentRecordingURL: URL?

    /// The in-flight transcription Task, if any. Stored so sleep/wake or a
    /// new recording start can cancel a stranded request (e.g. URLSession
    /// stuck on a dead socket after macOS wakes from sleep). Cleared when
    /// the result is delivered or discarded as stale.
    private var transcriptionTask: Task<Void, Never>?

    /// Monotonic counter incremented each time a new transcription is
    /// kicked off. The Task's continuation passes back the epoch it was
    /// launched under; if it no longer matches by the time the result
    /// arrives, the result is from a cancelled / superseded run and is
    /// dropped instead of being routed through finishTranscription (which
    /// would otherwise reset state mid-new-recording).
    private var transcriptionEpoch: UInt64 = 0

    /// Sticky banner at the top of the status menu that surfaces the last
    /// post-processing error without stealing focus. Cleared on: any new
    /// recording start, a successful transcription, or a run with
    /// post-processing disabled. Does NOT time out on its own.
    private var postProcessingErrorMenuItem: NSMenuItem?
    private var postProcessingErrorSeparator: NSMenuItem?

    /// While Fn is enabled but `fnKeyMonitor.start()` keeps failing (usually
    /// because Input Monitoring permission has not been granted yet), this
    /// timer polls every few seconds. It invalidates itself as soon as Fn
    /// starts successfully or the user disables the toggle.
    private var fnRetryTimer: Timer?

    /// True while the Settings hotkey recorder is armed. The Carbon hotkey
    /// is temporarily released so pressing the currently-bound combo during
    /// capture doesn't double as a real record/stop command, and the
    /// UserDefaults observer skips intermediate re-registrations while the
    /// user is mid-combo.
    private var isHotkeyRecorderArmed = false

    /// NotificationCenter observer tokens held so we can removeObserver on
    /// deinit. MenuBarController lives for the app lifetime in practice,
    /// so this is defensive hygiene rather than leak prevention.
    private var notificationTokens: [NSObjectProtocol] = []

    /// Sleep/wake observer tokens — separate from `notificationTokens`
    /// because they were registered with `NSWorkspace.shared.notificationCenter`,
    /// not `NotificationCenter.default`. Removing a token from the wrong
    /// center is a silent no-op.
    private var workspaceTokens: [NSObjectProtocol] = []

    init(showsOnboardingAutomatically: Bool = true) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureButton(recording: false)
        buildMenu()

        audioRecorder.onAutoStop = { [weak self] in
            MainActor.assumeIsolated {
                self?.handleAutoStop()
            }
        }
        audioRecorder.onRecordingError = { [weak self] message in
            MainActor.assumeIsolated {
                self?.setPostProcessingError(L10n.recordingErrorBanner(message), raw: true)
            }
        }
        hotkeyManager.onHotkey = { [weak self] in
            MainActor.assumeIsolated {
                self?.toggleRecording(nil, wantsRawOutput: false)
            }
        }
        hotkeyManager.onRawHotkey = { [weak self] in
            MainActor.assumeIsolated {
                self?.toggleRecording(nil, wantsRawOutput: true)
            }
        }

        fnKeyMonitor.onFnKeyPressed = { [weak self] in
            self?.toggleRecording(nil)
        }

        // React to Settings toggling the experimental Fn-key option or
        // changing the hotkey combo at runtime.
        let defaultsToken = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // While the recorder is mid-capture, intermediate @AppStorage
                // writes would otherwise try to re-register a half-new combo.
                // The disarm handler does the final sync.
                if self.isHotkeyRecorderArmed { return }
                self.syncHotkeyBindings()
            }
        }
        notificationTokens.append(defaultsToken)

        // Recorder arm/disarm uses synchronous delivery (queue: nil) so the
        // Carbon hotkey is released before the user's very next keystroke
        // can reach the live handler. Both observers run on the main thread
        // because the poster is always on the main thread.
        let armToken = NotificationCenter.default.addObserver(
            forName: .whisperHotHotkeyRecorderDidArm,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleRecorderArm()
            }
        }
        notificationTokens.append(armToken)

        let disarmToken = NotificationCenter.default.addObserver(
            forName: .whisperHotHotkeyRecorderDidDisarm,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleRecorderDisarm()
            }
        }
        notificationTokens.append(disarmToken)

        // Sleep/wake instrumentation (Step 1 of hang investigation).
        // Log-only for now: a future step cancels the in-flight transcription
        // task on willSleep and re-arms the hotkey on didWake.
        let willSleepToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWorkspaceWillSleep()
            }
        }
        workspaceTokens.append(willSleepToken)

        let didWakeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWorkspaceDidWake()
            }
        }
        workspaceTokens.append(didWakeToken)

        syncHotkeyBindings()

        // Enforce history retention on launch so aged records from prior
        // sessions are dropped even if the user last ran the app with
        // `historyRetentionDays = 0` and then changed it to a finite value.
        do {
            try historyStore.pruneNow()
        } catch {
            NSLog("WhisperHot: history prune at launch failed → \(error.localizedDescription)")
        }

        if showsOnboardingAutomatically {
            maybeShowOnboarding()
        }
    }

    deinit {
        // Defensive cleanup — MenuBarController normally lives for the app
        // lifetime, but explicit teardown keeps tests and future refactors
        // sane.
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        for token in workspaceTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        fnRetryTimer?.invalidate()
    }

    /// Single source of truth for the current hotkey transport. Fn and the
    /// Carbon ⌥⌘5 combo are mutually exclusive — the Settings toggle says
    /// "Use Fn instead", so we actually swap transports at runtime.
    ///
    /// Critical invariant: the user must ALWAYS have a working keyboard
    /// trigger. So when Fn is requested we try to start the monitor FIRST,
    /// and only unregister Carbon on success. On failure the Carbon
    /// fallback stays registered and a retry timer polls until Fn becomes
    /// available (e.g. after the user grants Input Monitoring in Settings).
    private func syncHotkeyBindings() {
        fnRetryTimer?.invalidate()
        fnRetryTimer = nil

        let combo = Preferences.hotkeyCombo
        let comboLabel = HotkeyFormatter.format(
            keyCode: Preferences.hotkeyKeyCode,
            modifiers: Preferences.hotkeyModifiers
        )

        if Preferences.fnKeyEnabled {
            if fnKeyMonitor.start() {
                hotkeyManager.unregister()
            } else {
                // Fn couldn't start. Make sure Carbon is registered as
                // fallback and schedule a retry.
                if !hotkeyManager.register(combo: combo) {
                    NSLog("WhisperHot: failed to register Carbon fallback hotkey \(comboLabel)")
                }
                NSLog("WhisperHot: Fn monitor unavailable (likely Input Monitoring permission pending). Carbon \(comboLabel) remains active; retrying every 3s.")
                scheduleFnRetryTimer()
            }
        } else {
            fnKeyMonitor.stop()
            if !hotkeyManager.register(combo: combo) {
                NSLog("WhisperHot: failed to register hotkey \(comboLabel)")
            }
        }
    }

    /// Called synchronously when the Settings recorder begins capturing.
    /// Releases the active Carbon hotkey so pressing the currently-bound
    /// combo during capture doesn't also toggle a real recording. Fn
    /// transport is left alone — the recorder UI is disabled whenever Fn
    /// is the active transport, so there is nothing to pause there.
    private func handleRecorderArm() {
        isHotkeyRecorderArmed = true
        fnRetryTimer?.invalidate()
        fnRetryTimer = nil
        hotkeyManager.unregister()
    }

    /// Called synchronously when the recorder finishes (commit, cancel,
    /// window close, or external disable). Re-applies preferences, which
    /// picks up whatever new combo the user just captured.
    private func handleRecorderDisarm() {
        isHotkeyRecorderArmed = false
        syncHotkeyBindings()
    }

    // MARK: - Sleep / wake

    /// macOS is about to sleep. Pre-emptively kill the in-flight
    /// transcription so its URLSession can't strand the app in
    /// `.transcribing` after wake — the kernel will close sockets out from
    /// under URLSession, but URLSession does not always observe that
    /// promptly, so a stuck request can outlive the sleep for
    /// `timeoutIntervalForResource` (minutes). Bumping the epoch makes any
    /// late-arriving result a no-op via the guard in
    /// `deliverTranscriptionResult`.
    ///
    /// Incomplete recordings are abandoned on sleep. A late stop completion
    /// is discarded using the same epoch as a late transcription result.
    private func handleWorkspaceWillSleep() {
        NSLog("WhisperHot: workspace willSleep (state=\(state), startingRec=\(isStartingRecording))")

        switch state {
        case .transcribing:
            transcriptionTask?.cancel()
            transcriptionTask = nil
            transcriptionEpoch &+= 1
            // Leave the WAV on disk (resetControllerStateToIdle clears the
            // active-recording marker but does not remove the file) — same
            // rationale as the `.failure` path of `finishTranscription`.
            // A user who picked `.untilQuit` / `.oneHour` / `.forever`
            // shouldn't lose the only audio copy because sleep interrupted
            // post-processing.
            resetControllerStateToIdle()

        case .recording:
            audioRecorder.resetAfterWake()
            resetControllerStateToIdle()

        case .idle:
            break
        }
    }

    /// UI / bookkeeping side of the recording cleanup, shared between the
    /// `.recording` willSleep branch and the dark-wake fallback in
    /// `handleWorkspaceDidWake`. Does NOT touch the audio recorder — call
    /// `audioRecorder.resetAfterWake()` first if the recorder side also
    /// needs to be cleared.
    private func cancelPreparation() {
        if let id = preparationID { LocalWhisperProvider.cancelPreparation(id) }
        preparationID = nil
    }

    private func resetControllerStateToIdle() {
        cancelPreparation()
        state = .idle
        recordMenuItem?.title = L10n.startRecording
        configureButton(recording: false)
        indicatorController.hide()
        recordingTarget = nil
        currentRecordingURL = nil
        AudioRetentionSweeper.activeRecordingURL = nil
    }

    /// macOS just woke. Belt-and-suspenders cleanup of any AVAudioEngine
    /// state that survived sleep (the willSleep handler does the bulk of
    /// the work, but a sleep that didn't go through willSleep — e.g. some
    /// dark-wake / hibernate edge cases — can leave the engine in a
    /// zombie state). Then re-register the Carbon hotkey to defend
    /// against a stale `EventHotKeyRef` after suspend.
    private func handleWorkspaceDidWake() {
        NSLog("WhisperHot: workspace didWake (state=\(state), startingRec=\(isStartingRecording))")
        // Idempotent — no-op if no session is active, otherwise nukes a
        // possibly-zombie engine without waiting on tap/writer queues.
        audioRecorder.resetAfterWake()
        // Dark-wake / hibernate path: the system can wake without firing
        // willSleep first, so the controller may still be sitting in
        // .recording (or .transcribing) with bookkeeping intact even
        // though the recorder side has just been wiped. Mirror the
        // willSleep cleanup so the UI doesn't lie about a "live" recording
        // that no longer exists, and so the next stopRecording call won't
        // throw `notRecording`.
        switch state {
        case .recording:
            resetControllerStateToIdle()
        case .transcribing:
            transcriptionTask?.cancel()
            transcriptionTask = nil
            transcriptionEpoch &+= 1
            resetControllerStateToIdle()
        case .idle:
            break
        }
        // Don't fight the Settings hotkey-recorder UI: handleRecorderArm()
        // intentionally unregistered Carbon for the capture session. If
        // sleep happens mid-capture, leave the recorder armed and let
        // handleRecorderDisarm() re-sync when it finishes.
        if isHotkeyRecorderArmed { return }
        syncHotkeyBindings()
    }

    private func scheduleFnRetryTimer() {
        dispatchPrecondition(condition: .onQueue(.main))
        let t = Timer(timeInterval: 3.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                // User turned Fn off while we were polling — stop.
                guard Preferences.fnKeyEnabled else {
                    timer.invalidate()
                    self.fnRetryTimer = nil
                    return
                }
                // Try to start. On success, retire Carbon and stop polling.
                if self.fnKeyMonitor.start() {
                    self.hotkeyManager.unregister()
                    NSLog("WhisperHot: Fn monitor recovered; Carbon fallback retired.")
                    timer.invalidate()
                    self.fnRetryTimer = nil
                }
            }
        }
        t.tolerance = 1.0
        RunLoop.main.add(t, forMode: .common)
        fnRetryTimer = t
    }

    private func maybeShowOnboarding() {
        let hasShown = UserDefaults.standard.bool(forKey: OnboardingWindowController.hasShownKey)
        if !hasShown {
            onboardingWindowController.show()
        }
    }

    // MARK: - UI construction

    private func configureButton(recording: Bool) {
        guard let button = statusItem.button else { return }
        let symbolName = recording ? "mic.fill" : "mic"
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "WhisperHot") {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = recording ? "● REC" : "WL"
        }
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.delegate = self
        // We manage enable state ourselves: the header row and the
        // provider-name placeholder on each submenu entry must stay
        // click-through, and the record button's enabled state flips
        // during a transcription.
        menu.autoenablesItems = false

        // Hidden by default; revealed on post-processing failure.
        let errorItem = NSMenuItem(
            title: "⚠ Post-processing failed",
            action: #selector(postProcessingErrorTapped(_:)),
            keyEquivalent: ""
        )
        errorItem.target = self
        errorItem.isHidden = true
        menu.addItem(errorItem)
        self.postProcessingErrorMenuItem = errorItem

        let retry = NSMenuItem(title: L10n.retryLocally, action: #selector(retryLocally), keyEquivalent: "")
        retry.target = self
        retry.isHidden = true
        menu.addItem(retry)
        retryMenuItem = retry

        let discard = NSMenuItem(title: L10n.deleteFailedRecording, action: #selector(deleteFailedRecording), keyEquivalent: "")
        discard.target = self
        discard.isHidden = true
        menu.addItem(discard)
        deleteFailedMenuItem = discard

        let errorSeparator = NSMenuItem.separator()
        errorSeparator.isHidden = true
        menu.addItem(errorSeparator)
        self.postProcessingErrorSeparator = errorSeparator

        // --- Status header row ---
        // Two lines, smaller gray font, disabled. Shows provider +
        // model on top and the current hotkey below. Refreshed on
        // every menuWillOpen so it's always current without needing
        // a global observer.
        let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        self.headerMenuItem = headerItem

        menu.addItem(.separator())

        let mainWindowItem = NSMenuItem(
            title: L10n.openWhisperHot,
            action: #selector(openMainWindow(_:)),
            keyEquivalent: ""
        )
        mainWindowItem.target = self
        menu.addItem(mainWindowItem)

        menu.addItem(.separator())

        // --- Primary: Start / Stop recording ---
        let recordItem = NSMenuItem(
            title: L10n.startRecording,
            action: #selector(toggleRecording(_:)),
            keyEquivalent: ""
        )
        recordItem.target = self
        menu.addItem(recordItem)
        self.recordMenuItem = recordItem

        menu.addItem(.separator())

        // --- Provider quick-switch submenu ---
        // Per codex's minimal-scope advice, ONLY the provider gets a
        // submenu. Language and post-processing preset live in
        // Settings — they're infrequent to change and would bloat the
        // root menu if exposed here.
        let providerParent = NSMenuItem(title: L10n.provider, action: nil, keyEquivalent: "")
        let providerMenu = NSMenu()
        providerMenu.autoenablesItems = false
        for p in TranscriptionProvider.allCases {
            let item = NSMenuItem(
                title: p.displayName,
                action: #selector(selectProvider(_:)),
                keyEquivalent: ""
            )
            item.target = self
            // `representedObject` holds the raw value so the action
            // handler is a one-liner lookup instead of a switch.
            item.representedObject = p.rawValue
            providerMenu.addItem(item)
        }
        providerParent.submenu = providerMenu
        menu.addItem(providerParent)
        self.providerSubmenu = providerMenu

        // --- Auto-offline-on-timeout toggle (ADR-014) ---
        let autoOfflineItem = NSMenuItem(
            title: L10n.autoOfflineOnTimeout,
            action: #selector(toggleAutoOfflineOnTimeout(_:)),
            keyEquivalent: ""
        )
        autoOfflineItem.target = self
        menu.addItem(autoOfflineItem)
        self.autoOfflineOnTimeoutMenuItem = autoOfflineItem

        menu.addItem(.separator())

        // --- Windows & commands ---
        let historyItem = NSMenuItem(
            title: L10n.history,
            action: #selector(openHistory(_:)),
            keyEquivalent: "h"
        )
        historyItem.target = self
        menu.addItem(historyItem)

        let settingsItem = NSMenuItem(
            title: L10n.settings,
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let onboardingItem = NSMenuItem(
            title: L10n.permissions,
            action: #selector(openOnboarding(_:)),
            keyEquivalent: ""
        )
        onboardingItem.target = self
        menu.addItem(onboardingItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(
            title: L10n.about,
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(
            title: L10n.quit,
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        // Initial populate so if the menu is opened before the first
        // preference change, the header and checkmark are already
        // correct rather than blank.
        refreshDynamicMenuState()

        statusItem.menu = menu
    }

    // MARK: - NSMenuDelegate

    /// Called every time the user clicks the status bar button. We
    /// recompute the header text and provider checkmark here so the
    /// menu is always in sync with the current Preferences, even if
    /// those preferences changed via Settings, a background sync, or
    /// the provider submenu itself the last time it was open.
    nonisolated func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            self.refreshDynamicMenuState()
        }
    }

    /// Rebuilds the header attributed title and the provider submenu
    /// checkmarks from current state. Cheap — runs in O(1 + providers).
    private func refreshDynamicMenuState() {
        // Re-localize menu titles on every open so language changes
        // from Settings take effect without relaunch.
        if let menu = statusItem.menu {
            for item in menu.items {
                // Match by action selector to find the right items
                if item.action == #selector(toggleRecording(_:)) {
                    if state == .recording {
                        item.title = L10n.stopRecording
                    } else if state == .transcribing {
                        item.title = L10n.transcribing
                    } else {
                        item.title = L10n.startRecording
                    }
                } else if item.action == #selector(openHistory(_:)) {
                    item.title = L10n.history
                } else if item.action == #selector(openSettings(_:)) {
                    item.title = L10n.settings
                } else if item.action == #selector(openMainWindow(_:)) {
                    item.title = L10n.openWhisperHot
                } else if item.action == #selector(openOnboarding(_:)) {
                    item.title = L10n.permissions
                } else if item.action == #selector(showAbout(_:)) {
                    item.title = L10n.about
                } else if item.action == #selector(toggleAutoOfflineOnTimeout(_:)) {
                    item.title = L10n.autoOfflineOnTimeout
                } else if item.action == #selector(quit(_:)) {
                    item.title = L10n.quit
                } else if item.submenu != nil && item.action == nil {
                    item.title = L10n.provider
                }
            }
        }

        // Header row content — three bits of info:
        //   Line 1:  current state (Recording / Transcribing / Ready) + provider + model
        //   Line 2:  "Hotkey: <combo>"   (or Fn transport reminder)
        let provider = Preferences.provider
        let modelLabel = Preferences.currentModel
        let hotkeyLabel = Preferences.fnKeyEnabled
            ? "Fn (🌐)"
            : HotkeyFormatter.format(
                keyCode: Preferences.hotkeyKeyCode,
                modifiers: Preferences.hotkeyModifiers
              )

        let stateLine: String
        switch state {
        case .idle:
            stateLine = "\(provider.shortName) · \(modelLabel)"
        case .recording:
            stateLine = "● Recording · \(provider.shortName)"
        case .transcribing:
            stateLine = "⋯ Transcribing · \(provider.shortName)"
        }

        let body = NSMutableAttributedString()
        body.append(NSAttributedString(
            string: stateLine + "\n",
            attributes: [
                .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        ))
        if Preferences.onDeviceOnly {
            body.append(NSAttributedString(string: L10n.onDeviceOnly + "\n"))
        }
        body.append(NSAttributedString(
            string: "Hotkey: \(hotkeyLabel)",
            attributes: [
                .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
        ))
        headerMenuItem?.attributedTitle = body

        // Provider submenu checkmark — exactly one item with .on,
        // everything else .off. We compare by rawValue (stored in
        // `representedObject`) so the loop does not allocate.
        let activeRaw = provider.rawValue
        providerSubmenu?.items.forEach { item in
            let match = (item.representedObject as? String) == activeRaw
            item.state = match ? .on : .off
            item.isEnabled = !Preferences.onDeviceOnly || match
        }

        // Auto-offline toggle: disable when local whisper.cpp isn't configured.
        // Without a local fallback, the toggle would silently no-op (the
        // FallbackTranscriptionService gates the timeout race on `let fallback`).
        let localReady = Preferences.isLocalWhisperReady
        refreshRetryActions()
        if let item = autoOfflineOnTimeoutMenuItem {
            item.isEnabled = localReady && !Preferences.onDeviceOnly
            item.state = (item.isEnabled && Preferences.autoOfflineOnTimeout) ? .on : .off
            item.toolTip = localReady ? nil : L10n.autoOfflineNeedsLocalWhisperTooltip
        }
    }

    // MARK: - Actions

    /// `wantsRawOutput` is true when the user pressed the Shift variant
    /// of the hotkey (e.g. ⌥⌘⇧5), requesting raw transcript without
    /// post-processing. The flag is captured at stop time and passed
    /// through to `kickOffTranscription`.
    private var pendingWantsRawOutput = false

    @objc private func toggleRecording(_ sender: Any?) {
        toggleRecording(sender, wantsRawOutput: false)
    }

    private func toggleRecording(_ sender: Any?, wantsRawOutput: Bool) {
        switch state {
        case .recording:
            pendingWantsRawOutput = wantsRawOutput
            stopRecordingFromMenu()
        case .transcribing:
            NSLog("WhisperHot: hotkey ignored — transcription in flight")
        case .idle:
            guard !isStartingRecording else { return }
            isStartingRecording = true
            Task { @MainActor in
                defer { self.isStartingRecording = false }
                let granted = await self.permissionsCoordinator.requestMicrophone()
                if granted {
                    self.startRecordingFromMenu()
                } else {
                    NSLog("WhisperHot: microphone access denied")
                    self.showMicrophoneDeniedAlert()
                }
            }
        }
    }

    private func startRecordingFromMenu() {
        // Any new recording attempt clears a stale post-processing banner
        // from a previous run. The new transcription is the authoritative
        // state going forward.
        setPostProcessingError(nil)
        captureRecordingTarget()
        do {
            let url = try audioRecorder.startRecording()
            currentRecordingURL = url
            recordingBeganOnDeviceOnly = Preferences.onDeviceOnly
            if Preferences.provider == .localWhisper {
                preparationID = LocalWhisperProvider(
                    binaryPath: Preferences.localWhisperBinaryPath,
                    modelPath: Preferences.localWhisperModelPath
                ).prepare(options: transcriptionOptions())
            }
            // Tell the retention sweeper not to delete the in-flight WAV
            // if the user hits "Wipe all" mid-session.
            AudioRetentionSweeper.activeRecordingURL = url
            NSLog("WhisperHot: recording → \(url.path)")
            state = .recording
            recordMenuItem?.title = L10n.stopRecording
            configureButton(recording: true)
            indicatorController.show(destination: pasteDestinationLabel())
            // Play AFTER the engine is armed so the chime is an honest
            // "recording started" signal. On open-mic/speaker setups the
            // chime may land in the first ~200ms of the WAV; Whisper treats
            // it as leading non-speech and the transcript is unaffected.
            playChimeIfEnabled(.start)
        } catch {
            NSLog("WhisperHot: start error → \(error.localizedDescription)")
            recordingTarget = nil
            currentRecordingURL = nil
            AudioRetentionSweeper.activeRecordingURL = nil
        }
    }

    private func playChimeIfEnabled(_ chime: SoundPlayer.Chime) {
        if Preferences.sounds {
            soundPlayer.play(chime)
        }
    }

    private func captureRecordingTarget() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            recordingTarget = front
            if let bid = front?.bundleIdentifier {
                NSLog("WhisperHot: paste target snapshot → \(bid)")
            }
        } else {
            recordingTarget = nil
            NSLog("WhisperHot: paste target snapshot → none (WhisperHot is frontmost)")
        }
    }

    /// Human-readable destination for the recording indicator: the app that
    /// is expected to receive the transcript via auto-paste, or the clipboard
    /// otherwise. Mirrors the persistent PasteService guards knowable at
    /// record start (auto-paste on, a valid target, Accessibility granted);
    /// the pasteboard is always seeded, and a late focus change or secure
    /// input field can still downgrade the actual paste to copy-only.
    private func pasteDestinationLabel() -> String {
        if Preferences.autoPaste,
           AXIsProcessTrusted(),
           let name = recordingTarget?.localizedName,
           !name.isEmpty {
            return name
        }
        return L10n.indicatorClipboardTarget
    }

    private func stopRecordingFromMenu() {
        let wantsRaw = pendingWantsRawOutput
        pendingWantsRawOutput = false
        state = .transcribing
        transcriptionEpoch &+= 1
        let stopEpoch = transcriptionEpoch
        configureButton(recording: false)
        indicatorController.showTranscribing()
        playChimeIfEnabled(.stop)
        audioRecorder.stopRecording { [weak self] result in
            guard let self, self.transcriptionEpoch == stopEpoch else { return }
            switch result {
            case .success(let url):
                self.kickOffTranscription(audioURL: url, wantsRawOutput: wantsRaw, forceOnDevice: self.recordingBeganOnDeviceOnly)
            case .failure(let error):
                self.resetControllerStateToIdle()
                self.setPostProcessingError(L10n.recordingErrorBanner(error.localizedDescription), raw: true)
            }
        }
    }

    private func handleAutoStop() {
        // Recorder stopped itself (e.g. audio configuration change). There is no
        // meaningful partial recording to transcribe — just return the menu to idle.
        resetControllerStateToIdle()
    }

    private func transcriptionOptions() -> TranscriptionOptions {
        var options = TranscriptionOptions()
        options.model = Preferences.currentModel
        options.language = Preferences.language
        let hints = Preferences.vocabularyHints.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hints.isEmpty {
            options.prompt = hints
        }
        return options
    }

    private func kickOffTranscription(audioURL: URL, wantsRawOutput: Bool, forceOnDevice: Bool) {
        // Defensive: cancel a stranded prior task before launching a new one.
        // The state-machine guards against re-entry while .transcribing, but
        // sleep/wake and future code paths may bypass that guard.
        transcriptionTask?.cancel()
        transcriptionEpoch &+= 1
        let myEpoch = transcriptionEpoch

        state = .transcribing
        recordMenuItem?.title = L10n.transcribing

        // Snapshot all preferences on the main actor, then hand off to
        // TranscriptionCoordinator which runs the full pipeline off-main.
        let coordinator = TranscriptionCoordinator.fromPreferences(
            provider: Preferences.provider,
            recordingTarget: recordingTarget,
            wantsRawOutput: wantsRawOutput,
            forceOnDevice: forceOnDevice
        )

        let options = transcriptionOptions()
        NSLog("WhisperHot: transcription task launching (epoch=\(myEpoch))")
        transcriptionTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = await coordinator.run(audioURL: audioURL, options: options)
            await self?.deliverTranscriptionResult(outcome: outcome, epoch: myEpoch)
        }
    }

    /// Routes a transcription Task's result back to `finishTranscription` only
    /// if it is still the current run. A result whose epoch no longer matches
    /// `transcriptionEpoch` is from a Task that was cancelled (sleep/wake) or
    /// superseded (new recording started before old result arrived); routing
    /// that through finishTranscription would reset state in the middle of an
    /// unrelated user action.
    private func deliverTranscriptionResult(outcome: TranscriptionCoordinator.Outcome, epoch: UInt64) {
        guard epoch == transcriptionEpoch else {
            NSLog("WhisperHot: discarding stale transcription result (epoch=\(epoch), current=\(transcriptionEpoch))")
            return
        }
        transcriptionTask = nil
        cancelPreparation()
        finishTranscription(outcome: outcome)
    }

    private func finishTranscription(outcome: TranscriptionCoordinator.Outcome) {
        state = .idle
        recordMenuItem?.title = L10n.startRecording
        indicatorController.hide()
        let target = recordingTarget
        recordingTarget = nil
        let lastAudioURL = currentRecordingURL
        currentRecordingURL = nil
        switch outcome {
        case .success(let result):
            NSLog("WhisperHot: transcript (\(result.providerModel)) → \(result.text.count) chars")
            if case .succeeded(let model, let preset) = result.postProcessing {
                NSLog("WhisperHot: post-processed via \(model) (\(preset))")
            }
            let wasRetry = lastAudioURL != nil && lastFailedRecording?.url == lastAudioURL
            let pasteTarget = Preferences.autoPaste && !wasRetry ? target : nil
            let pasteOutcome = pasteService.deliver(text: result.text, targetApp: pasteTarget)
            NSLog("WhisperHot: paste outcome → \(pasteOutcome.description)")
            if wasRetry, case .pasteboardWriteFailed = pasteOutcome {
                setPostProcessingError(L10n.copyFailed, raw: true)
                AudioRetentionSweeper.activeRecordingURL = nil
                return
            }
            if wasRetry { lastFailedRecording = nil }
            playChimeIfEnabled(.done)

            // Non-modal signal: post-processing failure or offline fallback
            // shows up as a sticky banner at the top of the status menu.
            if result.usedOfflineFallback {
                setPostProcessingError(L10n.offlineFallbackBanner, raw: true)
            } else {
                switch result.postProcessing {
                case .failed(let reason):
                    setPostProcessingError(reason)
                case .succeeded, .none:
                    setPostProcessingError(wasRetry ? L10n.retryCopied : nil, raw: true)
                }
            }

            // Persist to encrypted history if the user opted in.
            var historyAppendSucceeded = true
            if Preferences.historyEnabled {
                let record = TranscriptRecord(
                    text: result.text,
                    providerModel: result.providerModel,
                    postProcessing: result.postProcessing
                )
                do {
                    try historyStore.append(record)
                } catch {
                    historyAppendSucceeded = false
                    NSLog("WhisperHot: history append failed → \(error.localizedDescription)")
                }
            }

            // Retention — on success, `.immediate` removes the WAV right away
            // UNLESS the user asked for history and that append failed. In
            // that case the raw WAV is the only remaining recovery artifact,
            // so we keep it for the startup sweep to clean up later.
            let historyOK = !Preferences.historyEnabled || historyAppendSucceeded
            if Preferences.audioRetention == .immediate, historyOK, let url = lastAudioURL {
                AudioRetentionSweeper.delete(url)
            }
        case .noSpeech:
            setPostProcessingError(L10n.noSpeech, raw: true)
            if let url = lastAudioURL {
                if lastFailedRecording?.url == url { lastFailedRecording = nil }
                if Preferences.audioRetention == .immediate { AudioRetentionSweeper.delete(url) }
            }
        case .failure(let message):
            if let url = lastAudioURL { lastFailedRecording = FailedDictation(url: url) }
            NSLog("WhisperHot: transcription error")
            // Show error banner in menu so user knows something went wrong
            setPostProcessingError(L10n.transcriptionErrorBanner(message), raw: true)
            // Failure path intentionally does NOT delete the audio file:
            // leaving it gives the startup sweep (or the user) a retry
            // window. The sweep still enforces the configured max age.
        }

        // The recording is no longer in flight.
        AudioRetentionSweeper.activeRecordingURL = nil
    }

    private func refreshRetryActions() {
        if let recording = lastFailedRecording, !recording.isAvailable(retention: Preferences.audioRetention) {
            lastFailedRecording = nil
        }
        let hidden = lastFailedRecording == nil
        retryMenuItem?.isHidden = hidden
        retryMenuItem?.isEnabled = state == .idle && Preferences.isLocalWhisperReady
        retryMenuItem?.title = L10n.retryLocally
        deleteFailedMenuItem?.isHidden = hidden
        deleteFailedMenuItem?.isEnabled = state == .idle
        deleteFailedMenuItem?.title = L10n.deleteFailedRecording
    }

    @objc private func retryLocally() {
        refreshRetryActions()
        guard state == .idle, !isStartingRecording, Preferences.isLocalWhisperReady,
              let url = lastFailedRecording?.url else { return }
        setPostProcessingError(nil)
        recordingTarget = nil
        currentRecordingURL = url
        AudioRetentionSweeper.activeRecordingURL = url
        indicatorController.show(destination: L10n.indicatorClipboardTarget)
        indicatorController.showTranscribing()
        kickOffTranscription(audioURL: url, wantsRawOutput: true, forceOnDevice: true)
    }

    @objc private func deleteFailedRecording() {
        guard state == .idle, let url = lastFailedRecording?.url else { return }
        AudioRetentionSweeper.delete(url)
        refreshRetryActions()
        if lastFailedRecording == nil { setPostProcessingError(nil) }
    }

    private func setPostProcessingError(_ error: String?, raw: Bool = false) {
        if let error {
            let truncated = error.count > 80 ? String(error.prefix(80)) + "…" : error
            postProcessingErrorMenuItem?.title = raw ? truncated : "⚠ Post-processing: \(truncated)"
            postProcessingErrorMenuItem?.toolTip = error
            postProcessingErrorMenuItem?.isHidden = false
            postProcessingErrorSeparator?.isHidden = false
        } else {
            postProcessingErrorMenuItem?.isHidden = true
            postProcessingErrorSeparator?.isHidden = true
            postProcessingErrorMenuItem?.toolTip = nil
        }
    }

    @objc private func postProcessingErrorTapped(_ sender: Any?) {
        settingsWindowController.show()
    }

    @objc private func openSettings(_ sender: Any?) {
        settingsWindowController.show()
    }

    @objc private func openMainWindow(_ sender: Any?) {
        openMainWindowHandler?()
    }

    /// Provider quick-switch from the status menu. Writes the new
    /// raw value to Preferences; everything downstream (next
    /// transcription, header refresh) picks it up automatically.
    @objc private func selectProvider(_ sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let raw = item.representedObject as? String,
              let picked = TranscriptionProvider(rawValue: raw) else {
            return
        }
        if Preferences.onDeviceOnly || picked == Preferences.provider { return }
        UserDefaults.standard.set(picked.rawValue, forKey: Preferences.Key.provider)
    }

    @objc private func toggleAutoOfflineOnTimeout(_ sender: Any?) {
        guard !Preferences.onDeviceOnly else { return }
        let next = !Preferences.autoOfflineOnTimeout
        UserDefaults.standard.set(next, forKey: Preferences.Key.autoOfflineOnTimeout)
        autoOfflineOnTimeoutMenuItem?.state = next ? .on : .off
    }

    @objc private func showAbout(_ sender: Any?) {
        let bundleShort = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let bundleBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        let alert = NSAlert()
        alert.messageText = "WhisperHot"
        alert.informativeText = """
        Version \(bundleShort) (build \(bundleBuild))
        Personal macOS menu-bar voice-to-text.
        Signed locally with whisper-hot-local (self-signed).
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func openOnboarding(_ sender: Any?) {
        onboardingWindowController.show()
    }

    @objc private func openHistory(_ sender: Any?) {
        historyWindowController.show()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    // MARK: - Main window bridge

    var historyStoreForInterface: HistoryStore { historyStore }
    var permissionsCoordinatorForInterface: PermissionsCoordinator { permissionsCoordinator }

    func interfaceSnapshot() -> InterfaceSnapshot {
        let mode: InterfaceMode
        switch state {
        case .idle:
            mode = .idle
        case .recording:
            mode = .recording
        case .transcribing:
            mode = .transcribing
        }

        let hotkeyLabel = Preferences.fnKeyEnabled
            ? "Fn (🌐)"
            : HotkeyFormatter.format(
                keyCode: Preferences.hotkeyKeyCode,
                modifiers: Preferences.hotkeyModifiers
            )

        return InterfaceSnapshot(
            mode: mode,
            providerName: Preferences.provider.shortName,
            providerModel: Preferences.currentModel,
            hotkeyLabel: hotkeyLabel,
            postProcessingEnabled: Preferences.postProcessingEnabled,
            postProcessingProviderName: Preferences.ppProvider.displayName,
            postProcessingPresetName: Preferences.postProcessingPreset.displayName,
            contextRoutingEnabled: Preferences.contextRoutingEnabled,
            historyEnabled: Preferences.historyEnabled,
            localWhisperReady: Preferences.isLocalWhisperReady,
            autoOfflineOnTimeout: !Preferences.onDeviceOnly && Preferences.autoOfflineOnTimeout,
            autoPasteEnabled: Preferences.autoPaste
        )
    }

    func toggleRecordingFromInterface(wantsRawOutput: Bool = false) {
        toggleRecording(nil, wantsRawOutput: wantsRawOutput)
    }

    func openSettingsFromInterface() {
        settingsWindowController.show()
    }

    func openHistoryFromInterface() {
        historyWindowController.show()
    }

    func openOnboardingFromInterface() {
        onboardingWindowController.show()
    }

    // MARK: - Error UI

    private func showMicrophoneDeniedAlert() {
        let alert = NSAlert()
        alert.messageText = "Microphone access denied"
        alert.informativeText = """
        WhisperHot needs microphone access to record audio.
        Open System Settings → Privacy & Security → Microphone and enable WhisperHot.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            permissionsCoordinator.openMicrophoneSettings()
        }
    }

}
