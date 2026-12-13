import AppKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public nonisolated override init() { super.init() }
    private var menuBarController: MenuBarController?
    private var mainWindowController: MainWindowController?
    private var menuLanguage: AppLanguage?
    private var languageObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Retention housekeeping before any recording work starts.
        if Preferences.audioRetention == .untilQuit {
            // .untilQuit means "only keep for the current session". If the
            // prior run force-quit or crashed, `applicationWillTerminate`
            // never fired, so stragglers from that session are still on
            // disk. Wipe them now — this is the launch-side guarantee for
            // the policy. No session is in flight yet, so `includingActive`
            // can be true (there is no active file to protect).
            AudioRetentionSweeper.wipeAll(includingActive: true)
        } else {
            AudioRetentionSweeper.sweepStragglers()
        }

        let menuController = MenuBarController()
        let mainController = MainWindowController(menuBarController: menuController)
        menuController.openMainWindowHandler = { [weak mainController] section in
            mainController?.show(section)
        }
        menuBarController = menuController
        mainWindowController = mainController
        refreshApplicationMenu()
        languageObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshApplicationMenu() }
        }
        mainController.show()
    }

    private func refreshApplicationMenu() {
        guard menuLanguage != L10n.lang else { return }
        menuLanguage = L10n.lang
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            return menu
        }

        let app = submenu("WhisperHot")
        app.addItem(withTitle: L10n.about, action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(withTitle: L10n.settings, action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L10n.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu(L10n.editMenu)
        edit.addItem(withTitle: L10n.undo, action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L10n.redo, action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L10n.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L10n.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L10n.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L10n.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = submenu(L10n.windowMenu)
        window.addItem(withTitle: L10n.mainDashboard, action: #selector(showDashboard), keyEquivalent: "1").target = self
        window.addItem(withTitle: L10n.history, action: #selector(showHistory), keyEquivalent: "2").target = self
        window.addItem(.separator())
        window.addItem(withTitle: L10n.close, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    @objc private func showAbout() { mainWindowController?.show(.settings(.updates)) }
    @objc private func showSettings() { mainWindowController?.show(.settings(.recording)) }
    @objc private func showDashboard() { mainWindowController?.show(.dashboard) }
    @objc private func showHistory() { mainWindowController?.show(.history) }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindowController?.show()
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        menuBarController?.prepareForTermination()
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
        // Honor the `.untilQuit` retention policy — wipe every audio file
        // on app quit when the user opted into that setting, INCLUDING
        // any file the sweeper would normally protect as an in-flight
        // recording. At shutdown we are ending the session anyway.
        if Preferences.audioRetention == .untilQuit {
            AudioRetentionSweeper.wipeAll(includingActive: true)
        }
    }
}
