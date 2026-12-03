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

    func launch(audioFile: URL?) throws -> OfflineCommand {
        try OfflineCommand(executable: binaryPath, arguments: arguments(input: audioFile?.path ?? "-"),
                           acceptsInput: audioFile == nil)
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
    private var pending: (id: UUID, command: WhisperCLICommand, process: OfflineCommand)?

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
                  let child = try? command.launch(audioFile: nil) else { return }
            self.pending = (id, command, child)
            self.queue.asyncAfter(deadline: .now() + self.idleLimit) { [weak self, weak child] in
                guard let self, let child, self.pending?.process === child else { return }
                self.discard()
            }
        }
        return id
    }

    func take(_ command: WhisperCLICommand) async -> OfflineCommand? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let pending = self.pending else { return continuation.resume(returning: nil) }
                self.pending = nil
                guard pending.command == command, pending.process.isRunning else {
                    pending.process.cancel()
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

    deinit { pending?.process.cancel() }

    private func discard() {
        pending?.process.cancel()
        pending = nil
    }
}
