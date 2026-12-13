import AVFoundation
import XCTest
@testable import WhisperHotLib

final class LocalTranscriptionPipelineTests: XCTestCase {
    func testFailedLocalEditorKeepsRecognitionAndDictionaryCorrections() async throws {
        let directory = try makeDirectory()
        let whisper = try script(in: directory, name: "whisper", body: "echo 'свифт готов'")
        let llama = try script(in: directory, name: "llama", body: """
            /bin/cat >/dev/null
            echo 'private fixture text' >&2
            exit 42
            """)
        let audio = directory.appendingPathComponent("speech.wav")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                                 channels: 1, interleaved: false))
        do {
            let file = try AVAudioFile(forWriting: audio, settings: format.settings,
                                       commonFormat: .pcmFormatInt16, interleaved: false)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1))
            buffer.frameLength = 1
            buffer.int16ChannelData?[0][0] = 123
            try file.write(from: buffer)
        }
        let model = directory.appendingPathComponent("fixture.bin")
        try Data().write(to: model)
        // The Settings field accepts a home-relative executable and model.
        let relative = "~/Library/Caches/" + directory.lastPathComponent + "/"
        let processor = LocalLLMProcessor(binaryPath: relative + llama.lastPathComponent,
                                          modelPath: relative + model.lastPathComponent)
        let coordinator = TranscriptionCoordinator(
            service: LocalWhisperProvider(binaryPath: whisper.path, modelPath: model.path),
            localLLMProcessor: processor, postProcessingOptions: .init(preset: .cleanup, customPrompt: ""),
            wordReplacements: [WordReplacement(from: "свифт", to: "Swift")]
        )
        guard case .success(let result) = await coordinator.run(audioURL: audio, options: .init(language: .ru)) else {
            return XCTFail("Local dictation must remain available when its optional editor fails")
        }
        XCTAssertEqual(result.text, "Swift готов")
        XCTAssertEqual(result.providerModel, "local/fixture.bin")
        guard case .failed(let reason) = result.postProcessing else { return XCTFail("Missing editor failure") }
        XCTAssertTrue(reason.contains("llama-cli"))
        XCTAssertTrue(reason.contains("42"))
        XCTAssertFalse(reason.contains("private fixture text"))
    }

    func testWhisperReportsExitCodeWithoutReturningStderr() async throws {
        let directory = try makeDirectory()
        let cli = try script(in: directory, name: "whisper", body: "echo 'private fixture text' >&2; exit 23")
        let file = directory.appendingPathComponent("fixture")
        try Data([1]).write(to: file)
        let provider = LocalWhisperProvider(binaryPath: cli.path, modelPath: file.path)
        do {
            _ = try await provider.transcribe(audioURL: file, options: .init())
            XCTFail("Expected an error from the local CLI")
        } catch let error as TranscriptionError {
            guard case .localProcessFailed(let code) = error else { return XCTFail("Unexpected error: \(error)") }
            XCTAssertEqual(code, 23)
            XCTAssertFalse(error.localizedDescription.contains("private fixture text"))
        }
    }

    func testOversizedPreparedOutputFailsWithoutReturningPartialTextOrStartingASecondCLI() async throws {
        let directory = try makeDirectory()
        let cli = try script(in: directory, name: "whisper", body: """
            echo called >> "${0%/*}/runs"
            /bin/cat >/dev/null
            /usr/bin/head -c 16777217 /dev/zero
            """)
        let file = directory.appendingPathComponent("fixture")
        try Data([1]).write(to: file)
        let preparation = WhisperCLIPreparation(supportsStdin: { _ in true })
        let provider = LocalWhisperProvider(binaryPath: cli.path, modelPath: file.path, preparation: preparation)
        provider.prepare(options: .init())
        do {
            _ = try await provider.transcribe(audioURL: file, options: .init())
            XCTFail("Oversized output must not become a transcript")
        } catch OfflineCommand.Failure.outputLimitExceeded {}
        let runs = try String(contentsOf: directory.appendingPathComponent("runs"), encoding: .utf8)
        XCTAssertEqual(runs, "called\n")
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/WhisperHot-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func script(in directory: URL, name: String, body: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
}
