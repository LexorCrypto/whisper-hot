import AppKit
import Carbon.HIToolbox
import ServiceManagement
import XCTest
@testable import WhisperHotLib

final class PanelAndPrivacyTests: XCTestCase {
    @MainActor
    func testLoginStatusDoesNotInferInstallationLocationFromMissingService() {
        let message = LaunchAtLoginController.statusDescription
        XCTAssertEqual(message(.enabled), "")
        XCTAssertEqual(message(.notRegistered), "")
        XCTAssertEqual(message(.requiresApproval), L10n.loginPending)
        let missing = message(.notFound)
        XCTAssertFalse(missing.isEmpty)
        XCTAssertFalse(missing.contains("Программы"))
        XCTAssertFalse(missing.contains("Applications"))
    }

    func testDelayedRecordingNeverChangesPasteTarget() {
        let own = ProcessInfo.processInfo.processIdentifier
        let expected = own + 1
        XCTAssertTrue(MenuBarController.matchesTarget(expected: expected, frontmost: expected, terminated: false))
        XCTAssertFalse(MenuBarController.matchesTarget(expected: expected, frontmost: own + 2, terminated: false))
        XCTAssertFalse(MenuBarController.matchesTarget(expected: expected, frontmost: nil, terminated: false))
        XCTAssertFalse(MenuBarController.matchesTarget(expected: nil, frontmost: expected, terminated: false))
        XCTAssertFalse(MenuBarController.matchesTarget(expected: expected, frontmost: expected, terminated: true))
        XCTAssertFalse(MenuBarController.matchesTarget(expected: own, frontmost: own, terminated: false))
    }

    func testQuitStopsPreparedAndRunningCommandsAndBlocksLateLaunches() async throws {
        let session = OfflineCommand.Session()
        let prepared = try OfflineCommand(executable: "/bin/cat", arguments: [], acceptsInput: true, session: session)
        let active = try OfflineCommand(executable: "/bin/sleep", arguments: ["15"], acceptsInput: false, session: session)
        defer { session.shutdown() }
        XCTAssertTrue(prepared.isRunning && active.isRunning)
        session.shutdown()
        for _ in 0..<100 where prepared.isRunning || active.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(prepared.isRunning || active.isRunning)
        XCTAssertThrowsError(try OfflineCommand(executable: "/bin/cat", arguments: [], acceptsInput: false, session: session)) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    @MainActor
    func testWipeAndSweepOnlyTouchEligibleRecordings() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: folder) }

        func wav() -> URL { folder.appendingPathComponent(UUID().uuidString + ".wav") }
        let old = wav(), active = wav(), recent = wav(), directory = wav(), link = wav()
        let other = folder.appendingPathComponent("keep.wav")
        for url in [old, active, recent, other] { try Data([1]).write(to: url) }
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        try files.createSymbolicLink(at: link, withDestinationURL: other)
        for url in [old, active] {
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 60)], ofItemAtPath: url.path)
        }
        AudioRetentionSweeper.removeRecordings(in: folder, olderThan: Date(timeIntervalSince1970: 120), keeping: active)
        XCTAssertFalse(files.fileExists(atPath: old.path))
        XCTAssertTrue(files.fileExists(atPath: recent.path))
        AudioRetentionSweeper.removeRecordings(in: folder, olderThan: nil, keeping: active)
        XCTAssertFalse(files.fileExists(atPath: recent.path))
        for url in [active, directory, link, other] { XCTAssertTrue(files.fileExists(atPath: url.path)) }
        AudioRetentionSweeper.removeRecordings(in: folder, olderThan: nil, keeping: nil)
        XCTAssertFalse(files.fileExists(atPath: active.path))
    }

    @MainActor
    func testLegacyShortcutPreferencesCannotTrapOrBindOrdinaryTyping() {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        var values = original
        values[Preferences.Key.hotkeyKeyCode] = -1
        values[Preferences.Key.hotkeyModifiers] = shiftKey
        defaults.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        XCTAssertEqual(Preferences.hotkeyCombo, .defaultCombo)
        let fallback = HotkeyFormatter.format(keyCode: kVK_ANSI_5, modifiers: cmdKey | optionKey)
        for invalidCode in [-1, 128, Int.max] {
            XCTAssertEqual(HotkeyFormatter.format(keyCode: invalidCode, modifiers: shiftKey), fallback)
        }
        values[Preferences.Key.hotkeyKeyCode] = 0
        values[Preferences.Key.hotkeyModifiers] = cmdKey | shiftKey
        defaults.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        XCTAssertEqual(Preferences.hotkeyCombo, .init(keyCode: 0, modifiers: UInt32(cmdKey | shiftKey)))
    }

    @MainActor
    func testMeterFreezesAtStopAndResetsBetweenTakes() async throws {
        let meter = IndicatorViewModel { 0.02 }
        meter.start(destination: "Test")
        defer { meter.stop() }
        for _ in 0..<50 where meter.level == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertGreaterThan(meter.level, 0.35)
        meter.startTranscribing()
        let elapsed = meter.elapsed
        XCTAssertEqual(meter.level, 0)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(meter.elapsed, elapsed)
        meter.start()
        XCTAssertEqual(meter.elapsed, 0)
        XCTAssertNil(meter.destination)
    }
}
