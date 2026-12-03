import XCTest
@testable import WhisperHotLib

final class OnDeviceDictationTests: XCTestCase {
    @MainActor
    func testOnDeviceModeAndLocalRetryIgnoreCloudProviders() {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        var settings = original
        settings[Preferences.Key.provider] = TranscriptionProvider.groq.rawValue
        settings[Preferences.Key.postProcessingProvider] = PostProcessingProvider.openAI.rawValue
        settings[Preferences.Key.postProcessingEnabled] = true
        settings[Preferences.Key.onDeviceOnly] = true
        defaults.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)

        XCTAssertEqual(Preferences.provider, .localWhisper)
        XCTAssertEqual(Preferences.ppProvider, .localLLM)
        let strict = TranscriptionCoordinator.fromPreferences(provider: .groq, recordingTarget: nil, wantsRawOutput: false)
        XCTAssertTrue(strict.service is LocalWhisperProvider)
        XCTAssertNil(strict.postProcessor)
        XCTAssertNotNil(strict.localLLMProcessor)

        settings[Preferences.Key.onDeviceOnly] = false
        defaults.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        XCTAssertEqual(Preferences.provider, .groq)
        XCTAssertEqual(Preferences.ppProvider, .openAI)
        let retry = TranscriptionCoordinator.fromPreferences(provider: .groq, recordingTarget: nil, wantsRawOutput: true, forceOnDevice: true)
        XCTAssertTrue(retry.service is LocalWhisperProvider)
        XCTAssertNil(retry.postProcessor)
        XCTAssertNil(retry.localLLMProcessor)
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
