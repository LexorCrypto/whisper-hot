import Darwin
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
        let pidText = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try XCTUnwrap(pid_t(pidText))
        XCTAssertEqual(kill(pid, 0), -1, "the directly launched CLI must be gone")
    }

    func testCancellationOverridesCustomCLIExitStatusAndStderr() async throws {
        let fixture = try Fixture()
        let task = Task { try await fixture.transcribe(.init(prompt: "wait in file mode")) }
        let marker = fixture.directory.appendingPathComponent("waiting")
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: marker.path) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled custom CLI returned a result")
        } catch is CancellationError {}
        let pidText = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try XCTUnwrap(pid_t(pidText))
        XCTAssertEqual(kill(pid, 0), -1)
    }

    func testCancelledReadDoesNotWaitForExitedWrappersChild() async throws {
        try await assertOrphanCancelled(prompt: "orphan")
    }

    func testCancellationTerminatesSilentChildAfterWrapperExit() async throws {
        try await assertOrphanCancelled(prompt: "silent orphan")
    }

    private func assertOrphanCancelled(prompt: String) async throws {
        let fixture = try Fixture()
        let ended = expectation(description: "cancel releases inherited output pipes")
        let task = Task {
            defer { ended.fulfill() }
            do {
                _ = try await fixture.transcribe(.init(prompt: prompt))
                XCTFail("Cancelled transcription returned a result")
            } catch is CancellationError {}
            catch { XCTFail("Unexpected error: \(error)") }
        }

        // The helper also observes this file and has its own time limit, so
        // it can finish independently even if the cancellation assertion fails.
        let finish = fixture.directory.appendingPathComponent("release")
        defer { try? Data().write(to: finish) }
        let marker = fixture.directory.appendingPathComponent("orphan")
        var ids: [pid_t] = []
        for _ in 0..<200 {
            ids = (try? String(contentsOf: marker, encoding: .utf8))?
                .split(whereSeparator: { $0.isWhitespace }).compactMap { pid_t($0) } ?? []
            if ids.count == 2, kill(ids[0], 0) == -1, errno == ESRCH { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard ids.count == 2 else {
            task.cancel()
            XCTFail("Wrapper did not start its helper")
            return
        }
        XCTAssertEqual(kill(ids[0], 0), -1, "fixture wrapper must already have exited")
        XCTAssertEqual(kill(ids[1], 0), 0, "fixture child must still hold the pipes")
        task.cancel()
        await fulfillment(of: [ended], timeout: 2)
        for _ in 0..<200 where kill(ids[1], 0) == 0 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(kill(ids[1], 0), -1, "owned helper must be gone even when it never writes to a pipe")
    }

    func testSuccessfulWrapperPreservesDelayedLargeOutputThroughEOF() async throws {
        let fixture = try Fixture()
        let sample = String(repeating: "a", count: 160_000)
        try Data(sample.utf8).write(to: fixture.audio)
        let result = try await fixture.transcribe(.init(prompt: "delayed output"))
        XCTAssertEqual(result.text, "first " + sample + " tail")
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
            if [ "$prompt" = "wait in file mode" ]; then
                printf 'custom error' >&2
                echo "$$" > "${model%/*}/waiting"
                exec /bin/sleep 10
            fi
            if [ "$prompt" = orphan ] || [ "$prompt" = "silent orphan" ]; then
                (
                    i=0
                    while [ ! -e "${model%/*}/release" ] && [ "$i" -lt 200 ]; do
                        if [ "$prompt" = orphan ]; then printf . >&2 || exit 0; fi
                        /bin/sleep 0.05
                        i=$((i + 1))
                    done
                ) &
                echo "$$ $!" > "${model%/*}/orphan"
                exit 0
            fi
            if [ "$prompt" = "delayed output" ]; then
                printf 'first '
                (/bin/sleep 0.1; /bin/cat "$input"; printf ' tail') &
                exit 0
            fi
            if [ "$input" = "-" ]; then
                [ "$output" = "/dev/null" ] || exit 0
                [ "$prompt" != "reject stdin" ] || exit 42
                source=stdin
                data=$(/bin/cat)
                if [ "$prompt" = wait ]; then
                    echo "$$" > "${model%/*}/waiting"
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
