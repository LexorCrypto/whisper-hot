import AVFoundation
import XCTest
@testable import WhisperHotLib

final class RecordingSilenceTests: XCTestCase {
    private actor Recognizer: TranscriptionService {
        private(set) var calls = 0
        func transcribe(audioURL: URL, options: TranscriptionOptions) async throws -> TranscriptionResult {
            calls += 1
            return TranscriptionResult(text: "sample", providerModel: "test")
        }
    }

    private func wav(frames: AVAudioFrameCount, lastSample: Int16 = 0) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                                channels: 1, interleaved: false))
        let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: false)
        if frames > 0 {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            buffer.frameLength = frames
            let samples = try XCTUnwrap(buffer.int16ChannelData?[0])
            samples.initialize(repeating: 0, count: Int(frames))
            samples[Int(frames) - 1] = lastSample
            try file.write(from: buffer)
        }
        return url
    }

    func testSilentAndEmptyRecordingsStopBeforeRecognition() async throws {
        let recognizer = Recognizer()
        let coordinator = TranscriptionCoordinator(service: recognizer, postProcessor: nil,
                                                   localLLMProcessor: nil, postProcessingOptions: nil,
                                                   wordReplacements: [])
        for frames: AVAudioFrameCount in [0, 9_000] {
            let url = try wav(frames: frames)
            guard case .noSpeech = await coordinator.run(audioURL: url, options: .init()) else {
                return XCTFail("Expected a no-speech outcome for \(frames) silent frames")
            }
        }
        let calls = await recognizer.calls
        XCTAssertEqual(calls, 0)
    }

    func testQuietestNonzeroSampleInFinalChunkReachesRecognition() async throws {
        let recognizer = Recognizer()
        let coordinator = TranscriptionCoordinator(service: recognizer, postProcessor: nil,
                                                   localLLMProcessor: nil, postProcessingOptions: nil,
                                                   wordReplacements: [])
        let url = try wav(frames: 9_001, lastSample: 1)
        guard case .success(let result) = await coordinator.run(audioURL: url, options: .init()) else {
            return XCTFail("A nonzero recording should reach recognition")
        }
        XCTAssertEqual(result.text, "sample")
        let calls = await recognizer.calls
        XCTAssertEqual(calls, 1)
    }

    func testCancellationStopsScan() async throws {
        let url = try wav(frames: 9_000)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try RecordingSilenceDetector.isSilent(url)
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }
}
