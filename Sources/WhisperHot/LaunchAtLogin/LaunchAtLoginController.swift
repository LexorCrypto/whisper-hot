import Foundation
import ServiceManagement

/// Thin wrapper over `SMAppService.mainApp` (macOS 13+). Registers the
/// current bundled app as a login item so WhisperHot launches when the
/// user signs in.
///
/// The service owns the login item. Reading its state never registers it.
/// A missing service can also occur in an installed app.
@MainActor
enum LaunchAtLoginController {
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    /// Enable or disable launch-at-login. Throws if SMAppService refuses
    /// to register/unregister (e.g. the app isn't in a valid install path,
    /// or the user previously denied Login Items approval).
    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            try service.register()
        } else {
            try service.unregister()
        }
    }

    /// Human-readable summary of the current status for display in Settings.
    static func statusDescription(_ status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered, .enabled:
            return ""
        case .requiresApproval:
            return L10n.loginPending
        case .notFound:
            return L10n.loginNotFound
        @unknown default:
            return L10n.loginUnknown
        }
    }

    static func describe(error: Error) -> String {
        let ns = error as NSError
        return "\(ns.localizedDescription) (\(ns.code))"
    }
}
