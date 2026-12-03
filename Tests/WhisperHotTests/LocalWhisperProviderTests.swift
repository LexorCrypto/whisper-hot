import Foundation
import XCTest
@testable import WhisperHotLib

final class LocalWhisperProviderTests: XCTestCase {
    func testPreparedProcessUsesPipeAndPreservesLanguageAndPrompt() async throws {
        let fixture = try Fixture()
        let options = TranscriptionOptions(language: .auto, prompt: "two words")
        fixture.provider.prepare(options: options)
        let result = try await fixture.transcribe(options)
        XCTAssertEqual(result.text, "stdin|auto|two words|fixture")
        XCTAssertEqual(result.providerModel, "local/model.bin")
        let next = try await fixture.transcribe(options)
        XCTAssertEqual(next.text, "file|auto|two words|fixture")
    }

    func testSettingsChangeAndBrokenWorkerUseFile() async throws {
        let fixture = try Fixture()
        fixture.provider.prepare(options: .init(language: .en))
        let result = try await fixture.transcribe(.init(language: .ru, prompt: "акроним"))
        XCTAssertEqual(result.text, "file|ru|акроним|fixture")
        let broken = TranscriptionOptions(language: .auto, prompt: "reject stdin")
        fixture.provider.prepare(options: broken)
        let fallback = try await fixture.transcribe(broken)
        XCTAssertEqual(fallback.text, "file|auto|reject stdin|fixture")
    }

    func testOldCancellationDoesNotDiscardNextRecordingAndIdleExpiryUsesFile() async throws {
        let fixture = try Fixture(idleLimit: 0.5)
        let options = TranscriptionOptions(language: .auto)
        let oldRecording = fixture.provider.prepare(options: options)
        fixture.provider.prepare(options: options)
        fixture.preparation.cancel(oldRecording)
        let next = try await fixture.transcribe(options)
        XCTAssertEqual(next.text, "stdin|auto||fixture")
        fixture.provider.prepare(options: options)
        try await Task.sleep(nanoseconds: 800_000_000)
        let expired = try await fixture.transcribe(options)
        XCTAssertEqual(expired.text, "file|auto||fixture")
    }

    func testCustomBinaryRunsOnlyOnTranscribe() async throws {
        let fixture = try Fixture(preparation: WhisperCLIPreparation())
        fixture.provider.prepare(options: .init())
        let result = try await fixture.transcribe(.init())
        XCTAssertEqual(result.text, "file|auto||fixture")
    }

    func testCancellationEndsClaimedChildWithoutRetryingTheFile() async throws {
        let fixture = try Fixture()
        let options = TranscriptionOptions(language: .auto, prompt: "wait")
        fixture.provider.prepare(options: options)
        let task = Task { try await fixture.transcribe(options) }
        let marker = fixture.directory.appendingPathComponent("waiting")
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: marker.path) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled transcription returned a result")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.directory.appendingPathComponent("retried").path))
    }

    private final class Fixture: @unchecked Sendable {
        let directory: URL
        let audio: URL
        let preparation: WhisperCLIPreparation
        let provider: LocalWhisperProvider

        init(idleLimit: TimeInterval = 60, preparation: WhisperCLIPreparation? = nil) throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let binary = directory.appendingPathComponent("cli")
            let model = directory.appendingPathComponent("model.bin")
            audio = directory.appendingPathComponent("sample.wav")
            self.preparation = preparation ?? WhisperCLIPreparation(idleLimit: idleLimit, supportsStdin: { _ in true })
            provider = LocalWhisperProvider(binaryPath: binary.path, modelPath: model.path, preparation: self.preparation)
            try Data("fixture".utf8).write(to: audio)
            try Data().write(to: model)
            let script = """
            #!/bin/sh
            while [ "$#" -gt 0 ]; do
                case "$1" in
                  -m) model="$2"; shift 2 ;;
                  -f) input="$2"; shift 2 ;;
                  -l) language="$2"; shift 2 ;;
                  -of) output="$2"; shift 2 ;;
                  --prompt) prompt="$2"; shift 2 ;;
                  *) shift ;;
                esac
            done
            if [ "$input" = "-" ]; then
                [ "$output" = "/dev/null" ] || exit 0
                [ "$prompt" != "reject stdin" ] || exit 42
                source=stdin
                data=$(/bin/cat)
                if [ "$prompt" = wait ]; then
                    : > "${model%/*}/waiting"
                    exec /bin/sleep 15
                fi
            else
                source=file
                data=$(/bin/cat "$input")
                if [ "$prompt" = wait ]; then : > "${model%/*}/retried"; fi
            fi
            echo "$source|$language|$prompt|$data"
            """
            try Data(script.utf8).write(to: binary)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        }

        func transcribe(_ options: TranscriptionOptions) async throws -> TranscriptionResult {
            try await provider.transcribe(audioURL: audio, options: options)
        }

        deinit { try? FileManager.default.removeItem(at: directory) }
    }
}
