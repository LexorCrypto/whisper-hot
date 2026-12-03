import AppKit
import XCTest
@testable import WhisperHotLib

final class OnDeviceDictationTests: XCTestCase {
    @MainActor
    func testNormalAndRawRoutesIgnorePersistedCloudSettings() {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        var legacy = original
        legacy["WhisperHot.provider"] = "groq"
        legacy["WhisperHot.postProcessingProvider"] = "custom"
        legacy["WhisperHot.customEndpointURL"] = "https://example.invalid"
        legacy["WhisperHot.onDeviceOnly"] = false
        legacy["WhisperHot.autoOfflineOnTimeout"] = false
        legacy[Preferences.Key.postProcessingEnabled] = true
        defaults.setVolatileDomain(legacy, forName: UserDefaults.argumentDomain)

        let ordinary = TranscriptionCoordinator.fromPreferences(route: DictationRoute(), recordingTarget: nil)
        XCTAssertTrue(ordinary.service is LocalWhisperProvider)
        XCTAssertNotNil(ordinary.localLLMProcessor)
        let raw = TranscriptionCoordinator.fromPreferences(route: DictationRoute(raw: true), recordingTarget: nil)
        XCTAssertTrue(raw.service is LocalWhisperProvider)
        XCTAssertNil(raw.localLLMProcessor)
    }

    @MainActor
    func testLocalCopyPreservesUnicodeText() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertTrue(PasteService.copy("Локально • Swift", to: board))
        XCTAssertEqual(board.string(forType: .string), "Локально • Swift")
    }

    func testFailedRecordingsRespectWipeAndRetention() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let modified = try XCTUnwrap(url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let recording = FailedDictation(url: url)
        XCTAssertTrue(recording.isAvailable(retention: .immediate, now: modified.addingTimeInterval(3599)))
        XCTAssertFalse(recording.isAvailable(retention: .oneHour, now: modified.addingTimeInterval(3600)))
        XCTAssertTrue(recording.isAvailable(retention: .untilQuit, now: modified.addingTimeInterval(86400)))
        try FileManager.default.removeItem(at: url)
        XCTAssertFalse(recording.isAvailable(retention: .forever))
    }
}
