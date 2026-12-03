import Darwin
import Foundation
import XCTest
@testable import WhisperHotLib

final class OfflineCommandTests: XCTestCase {
    func testLocalWhisperWorkerAndFileRetryCannotConnectToLoopback() async throws {
        let fixture = try Probe()
        try fixture.checkUnrestrictedControl()
        let preparation = WhisperCLIPreparation(supportsStdin: { _ in true })
        let provider = LocalWhisperProvider(binaryPath: fixture.binary.path, modelPath: fixture.file.path,
                                            preparation: preparation)
        provider.prepare(options: .init())
        let result = try await provider.transcribe(audioURL: fixture.file, options: .init())
        XCTAssertEqual(result.text, "blocked")
        // The prepared wrapper deliberately fails even with the sandbox.
        // Its ordinary file retry must run under exactly the same restriction.
        XCTAssertEqual(try fixture.attempts(), ["stdin blocked", "file blocked"])
    }

    func testLocalLLMAndItsSubprocessCannotConnectToLoopback() async throws {
        let fixture = try Probe()
        try fixture.checkUnrestrictedControl()
        let processor = LocalLLMProcessor(binaryPath: fixture.binary.path, modelPath: fixture.file.path)
        let result = try await processor.process(text: "synthetic", options: .init(preset: .cleanup, customPrompt: ""))
        XCTAssertEqual(result, "blocked")
        XCTAssertEqual(try fixture.attempts(), ["llm blocked"])
    }

    func testLocalLLMCancellationInterruptsBlockedPromptWrite() async throws {
        let fixture = try Probe()
        let script = """
        #!/bin/sh
        echo "$$" > "${0%/*}/waiting"
        exec /bin/sleep 8
        """
        try Data(script.utf8).write(to: fixture.binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.binary.path)
        let processor = LocalLLMProcessor(binaryPath: fixture.binary.path, modelPath: fixture.file.path)
        let done = expectation(description: "cancel releases full stdin pipe")
        let task = Task {
            defer { done.fulfill() }
            do {
                _ = try await processor.process(text: String(repeating: "sample ", count: 100_000),
                                                options: .init(preset: .cleanup, customPrompt: ""))
                XCTFail("Cancelled LLM returned a result")
            } catch is CancellationError {}
            catch { XCTFail("Unexpected LLM error: \(error)") }
        }
        let marker = fixture.directory.appendingPathComponent("waiting")
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: marker.path) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        task.cancel()
        await fulfillment(of: [done], timeout: 2)
    }

    /// The positive control proves this exact local listener is reachable.
    /// Inside the real provider the same nc command is a child of the
    /// shell wrapper and the kernel must refuse its TCP connection.
    private final class Probe: @unchecked Sendable {
        let directory: URL
        let file: URL
        let binary: URL
        let port: String
        let listener: Int32

        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            binary = directory.appendingPathComponent("local-cli")
            file = directory.appendingPathComponent("synthetic")
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let status = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                    guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
                          Darwin.bind(fd, addr, length) == 0, listen(fd, 12) == 0 else { return Int32(-1) }
                    return getsockname(fd, addr, &length)
                }
            }
            guard status == 0 else {
                let code = errno
                close(fd)
                throw POSIXError(.init(rawValue: code) ?? .EIO)
            }
            listener = fd
            port = String(UInt16(bigEndian: address.sin_port))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try Data("synthetic".utf8).write(to: file)
            let script = """
            #!/bin/sh
            while [ "$#" -gt 0 ]; do
                case "$1" in
                  -m) model="$2"; shift 2 ;;
                  -f) input="$2"; shift 2 ;;
                  *) shift ;;
                esac
            done
            case "$input" in
              -) mode=stdin; /bin/cat > /dev/null ;;
              /dev/stdin) mode=llm; /bin/cat > /dev/null ;;
              *) mode=file ;;
            esac
            result=$(LC_ALL=C /usr/bin/nc -zv -G 1 -w 1 127.0.0.1 \(port) 2>&1)
            case "$result" in
              *"Operation not permitted"*) state=blocked ;;
              *) state=unexpected ;;
            esac
            echo "$mode $state" >> "${model%/*}/attempts"
            if [ "$mode" = stdin ]; then exit 42; fi
            echo "$state"
            """
            try Data(script.utf8).write(to: binary)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        }

        func checkUnrestrictedControl() throws {
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
            check.arguments = ["-z", "-G", "1", "-w", "1", "127.0.0.1", port]
            check.standardOutput = FileHandle.nullDevice
            check.standardError = FileHandle.nullDevice
            try check.run()
            check.waitUntilExit()
            XCTAssertEqual(check.terminationStatus, 0, "positive control must reach loopback")
        }

        func attempts() throws -> [String] {
            try String(contentsOf: directory.appendingPathComponent("attempts"), encoding: .utf8)
                .split(separator: "\n").map(String.init)
        }

        deinit {
            close(listener)
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
