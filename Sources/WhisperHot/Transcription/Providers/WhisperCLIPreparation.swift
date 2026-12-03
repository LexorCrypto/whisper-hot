import Darwin
import Foundation

struct WhisperCLICommand: Equatable, Sendable {
    let binaryPath: String
    let modelPath: String
    let language: String
    let prompt: String?

    func arguments(input: String) -> [String] {
        // whisper.cpp defaults to English if -l is absent.
        var arguments = ["-m", modelPath, "-f", input, "-nt", "-np", "-l", language]
        if input == "-" {
            // With stdin, 1.8.4 also defaults its *output* name to "-".
            // That suppresses normal stdout segments unless a file format
            // is requested. A distinct base restores normal stdout; no
            // output-file format is enabled, so no transcript is written.
            arguments += ["-of", "/dev/null"]
        }
        if let prompt, !prompt.isEmpty { arguments += ["--prompt", prompt] }
        return arguments
    }

    var isHomebrewCLI: Bool {
        let binary = URL(fileURLWithPath: binaryPath).resolvingSymlinksInPath().standardizedFileURL
        return ["/opt/homebrew", "/usr/local"].contains { prefix in
            let installed = URL(fileURLWithPath: "\(prefix)/opt/whisper.cpp/bin/whisper-cli")
                .resolvingSymlinksInPath().standardizedFileURL
            return binary == installed && binary.path.hasPrefix("\(prefix)/Cellar/whisper.cpp/")
        }
    }
}

/// Owns at most one unused CLI. Once claimed, its running transcription
/// owns the process and can be cancelled independently of the next recording.
final class WhisperCLIPreparation: @unchecked Sendable {
    static let shared = WhisperCLIPreparation()
    private let queue = DispatchQueue(label: "WhisperHot.whisper.preparation", qos: .userInitiated)
    private let idleLimit: TimeInterval
    private let supportsStdin: @Sendable (WhisperCLICommand) -> Bool
    private var pending: (id: UUID, command: WhisperCLICommand, process: WhisperCLIProcess)?

    init(idleLimit: TimeInterval = 120,
         supportsStdin: @escaping @Sendable (WhisperCLICommand) -> Bool = { $0.isHomebrewCLI }) {
        self.idleLimit = idleLimit
        self.supportsStdin = supportsStdin
    }

    func prepare(_ command: WhisperCLICommand) -> UUID {
        let id = UUID()
        queue.async {
            self.discard()
            guard self.supportsStdin(command),
                  FileManager.default.isExecutableFile(atPath: command.binaryPath),
                  FileManager.default.isReadableFile(atPath: command.modelPath),
                  let child = try? WhisperCLIProcess(command: command, audioFile: nil) else { return }
            self.pending = (id, command, child)
            self.queue.asyncAfter(deadline: .now() + self.idleLimit) { [weak self, weak child] in
                guard let self, let child, self.pending?.process === child else { return }
                self.discard()
            }
        }
        return id
    }

    func take(_ command: WhisperCLICommand) async -> WhisperCLIProcess? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let pending = self.pending else { return continuation.resume(returning: nil) }
                self.pending = nil
                guard pending.command == command, pending.process.isRunning else {
                    pending.process.discardBeforeInput()
                    return continuation.resume(returning: nil)
                }
                continuation.resume(returning: pending.process)
            }
        }
    }

    func cancel(_ id: UUID) {
        queue.async {
            if self.pending?.id == id { self.discard() }
        }
    }

    deinit { pending?.process.discardBeforeInput() }

    private func discard() {
        pending?.process.discardBeforeInput()
        pending = nil
    }
}

/// Pipes are drained on independent queues even while a prepared child
/// waits for its WAV. File I/O and waits stay off the Swift executor.
final class WhisperCLIProcess: @unchecked Sendable {
    private let process = Process()
    private let stdin: FileHandle?
    private let stdout = DataBuffer()
    private let stderr = DataBuffer()
    private let drains = DispatchGroup()
    private let exit = DispatchGroup()

    var isRunning: Bool { process.isRunning }

    init(command: WhisperCLICommand, audioFile: URL?) throws {
        let input = audioFile == nil ? Pipe() : nil
        stdin = input?.fileHandleForWriting
        if let stdin {
            // A CLI that exits early must yield EPIPE without killing the app.
            guard fcntl(stdin.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
                throw POSIXError(.init(rawValue: errno) ?? .EIO)
            }
        }
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: command.binaryPath)
        process.arguments = command.arguments(input: audioFile?.path ?? "-")
        if let input { process.standardInput = input } else { process.standardInput = FileHandle.nullDevice }
        process.standardOutput = output
        process.standardError = errors
        let exit = self.exit
        exit.enter()
        process.terminationHandler = { _ in exit.leave() }
        do { try process.run() }
        catch {
            exit.leave()
            throw TranscriptionError.localProcessFailed(exitCode: -1, stderr: error.localizedDescription)
        }
        drain(output, into: stdout)
        drain(errors, into: stderr)
    }

    private func drain(_ pipe: Pipe, into buffer: DataBuffer) {
        DispatchQueue.global(qos: .utility).async(group: drains) {
            buffer.append(pipe.fileHandleForReading.readDataToEndOfFile())
        }
    }

    func discardBeforeInput() {
        cancel()
        try? stdin?.close()
    }

    func cancel() {
        // Both stock and custom CLIs are disposable. SIGKILL also interrupts
        // a blocked stdin write if a custom CLI ignores termination.
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Foundation launches a subprocess in its own process group on
        // macOS. A custom CLI may have children sharing its stdin/stderr.
        let target = getpgid(pid) == pid ? -pid : pid
        _ = kill(target, SIGKILL)
    }

    func transcript(feeding audioURL: URL?) async throws -> String {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let text: String = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        if let audioURL, let stdin = self.stdin {
                            defer { try? stdin.close() }
                            let file = try FileHandle(forReadingFrom: audioURL)
                            defer { try? file.close() }
                            while let data = try file.read(upToCount: 128 * 1024), !data.isEmpty {
                                try stdin.write(contentsOf: data)
                            }
                        }
                        self.exit.wait()
                        self.drains.wait()
                        guard self.process.terminationStatus == 0 else {
                            let message = String(decoding: self.stderr.snapshot(), as: UTF8.self)
                            throw TranscriptionError.localProcessFailed(exitCode: self.process.terminationStatus, stderr: message)
                        }
                        let text = String(decoding: self.stdout.snapshot(), as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { throw TranscriptionError.emptyTranscript }
                        continuation.resume(returning: text)
                    } catch {
                        self.cancel()
                        continuation.resume(throwing: error)
                    }
                }
            }
            try Task.checkCancellation()
            return text
        } onCancel: {
            self.cancel()
        }
    }
}
