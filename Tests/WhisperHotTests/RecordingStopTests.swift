import AVFoundation
import XCTest
@testable import WhisperHotLib

final class RecordingStopTests: XCTestCase {
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private func makeOutput() throws -> RecordingOutput {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return try RecordingOutput(file: AVAudioFile(forWriting: url, settings: format.settings,
                                                      commonFormat: .pcmFormatInt16, interleaved: true))
    }

    private func frames(_ count: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        buffer.int16ChannelData?[0].initialize(repeating: 0, count: Int(count))
        return buffer
    }

    @MainActor
    func testStopReturnsOnlyAfterLastTapWriteAndWAVIsReadable() async throws {
        let output = try makeOutput()
        let buffer = try frames(320)
        let stoppedEngine = expectation(description: "engine stopped off main")
        let completed = expectation(description: "closed WAV")
        output.tapGroup.enter()
        output.finish(stoppingEngine: {
            XCTAssertFalse(Thread.isMainThread)
            stoppedEngine.fulfill()
        }) { result in
            do {
                let url = try result.get()
                XCTAssertEqual(url, output.url)
                let wav = try AVAudioFile(forReading: url)
                XCTAssertEqual(wav.length, 320)
            } catch {
                XCTFail("Expected a finalized recording: \(error)")
            }
            completed.fulfill()
        }
        await fulfillment(of: [stoppedEngine], timeout: 2)
        output.write(buffer) { XCTFail($0) }
        output.tapGroup.leave()
        await fulfillment(of: [completed], timeout: 2)
    }

    @MainActor
    func testWriterTimeoutReportsOnceAndNextTakeFinishesWhileOldWriterIsBlocked() async throws {
        let old = try makeOutput()
        let fresh = try makeOutput()
        let heldWriter = DispatchSemaphore(value: 0)
        let firstResult = expectation(description: "old take timed out")
        let secondResult = expectation(description: "new take completed")
        let buffer = try frames(160)
        let duplicate = expectation(description: "late completion of old take")
        duplicate.isInverted = true
        var seen = false
        old.writerQueue.async { _ = heldWriter.wait(timeout: .now() + 5) }
        old.write(buffer) { XCTFail($0) }
        old.finish(timeout: .milliseconds(50), stoppingEngine: {}) { result in
            guard !seen else { duplicate.fulfill(); return }
            seen = true
            guard case .failure(AudioError.recordingStopTimedOut) = result else {
                XCTFail("Busy WAV delivered")
                firstResult.fulfill()
                return
            }
            firstResult.fulfill()
        }
        await fulfillment(of: [firstResult], timeout: 2)
        fresh.write(buffer) { XCTFail($0) }
        fresh.finish(stoppingEngine: {}) { result in
            XCTAssertEqual(try? result.get(), fresh.url)
            secondResult.fulfill()
        }
        await fulfillment(of: [secondResult], timeout: 2)
        heldWriter.signal()
        await fulfillment(of: [duplicate], timeout: 0.15)
    }

    @MainActor
    func testStuckTapTimesOutWithoutReturningPartialWAV() async throws {
        let output = try makeOutput()
        output.tapGroup.enter()
        defer { output.tapGroup.leave() }
        output.write(try frames(160)) { XCTFail($0) }
        let result = await withCheckedContinuation { continuation in
            output.finish(timeout: .milliseconds(50), stoppingEngine: {}) { continuation.resume(returning: $0) }
        }
        guard case .failure(AudioError.recordingStopTimedOut) = result else {
            return XCTFail("A take with a pending tap was delivered")
        }
    }

    @MainActor
    func testStalledEngineStopAlsoHonorsDeadline() async throws {
        let output = try makeOutput()
        let engine = DispatchSemaphore(value: 0)
        defer { engine.signal() }
        output.write(try frames(160)) { XCTFail($0) }
        let result = await withCheckedContinuation { continuation in
            output.finish(timeout: .milliseconds(50), stoppingEngine: {
                _ = engine.wait(timeout: .now() + 5)
            }) { continuation.resume(returning: $0) }
        }
        guard case .failure(AudioError.recordingStopTimedOut) = result else {
            return XCTFail("A take with a stalled engine was delivered")
        }
    }

    @MainActor
    func testFinalizedEmptyRecordingUsesNoSpeechPath() async throws {
        let output = try makeOutput()
        let result = await withCheckedContinuation { continuation in
            output.finish(stoppingEngine: {}) { continuation.resume(returning: $0) }
        }
        let url = try result.get()
        XCTAssertTrue(try RecordingSilenceDetector.isSilent(url))
    }

    @MainActor
    func testStopWhileWaitingForDeviceRetryRemovesEachInstalledTapOnce() throws {
        let engine = AVAudioEngine()
        let mixer = AVAudioMixerNode()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        engine.attach(mixer)
        engine.connect(mixer, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        defer { withExtendedLifetime(engine) {} }

        var tap = RecordingTap()
        tap.install(on: mixer, format: format) { _, _ in }
        let removeForDeviceChange = try XCTUnwrap(tap.detach())
        removeForDeviceChange()
        XCTAssertNil(tap.detach()) // rebuild of the old engine

        tap.install(on: mixer, format: format) { _, _ in }
        let removeAfterFailedStart = try XCTUnwrap(tap.detach())
        removeAfterFailedStart()
        XCTAssertNil(tap.detach()) // user stops during the retry delay
    }

    @MainActor
    func testFailedBufferPreventsTranscriptionEvenWithOtherValidFrames() async throws {
        let output = try makeOutput()
        output.write(try frames(160)) { XCTFail($0) }
        output.recordError("fixture conversion failure")
        let result = await withCheckedContinuation { continuation in
            output.finish(stoppingEngine: {}) { continuation.resume(returning: $0) }
        }
        guard case .failure(AudioError.incompleteRecording(let reason)) = result else {
            return XCTFail("Partial take was delivered")
        }
        XCTAssertEqual(reason, "fixture conversion failure")
    }
}
