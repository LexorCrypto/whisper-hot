import CryptoKit
import Foundation

/// Manages one-click installation of whisper.cpp binary (via Homebrew)
/// and GGML model download (from HuggingFace).
///
/// Usage:
///   1. Check status via `WhisperInstaller.status`
///   2. Call `install()` to run brew install + model download
///   3. Observe `progress` and `status` for UI updates
///
/// All state is @MainActor so SwiftUI can bind directly.
@MainActor
final class WhisperInstaller: ObservableObject {
    enum Status: Equatable {
        case notInstalled
        case installing(step: String)
        case downloading(progress: Double) // 0.0...1.0
        case installed
        case failed(message: String)
    }

    @Published private(set) var status: Status = .notInstalled

    private let modelsDir: URL
    private let defaultModelName = LocalWhisperModelArtifact.fileName

    /// Known Homebrew binary paths (ARM64 + Intel fallback)
    private let brewPaths = [
        "/opt/homebrew/bin/brew",
        "/usr/local/bin/brew"
    ]

    /// Known whisper-cli binary paths after Homebrew install
    private let whisperPaths = [
        "/opt/homebrew/bin/whisper-cli",
        "/usr/local/bin/whisper-cli",
        "/opt/homebrew/bin/whisper",
        "/usr/local/bin/whisper"
    ]

    private var downloadTask: URLSessionDownloadTask?
    private var downloadID: UUID?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        modelsDir = appSupport.appendingPathComponent("WhisperHot/models", isDirectory: true)
        refreshStatus()
    }

    // MARK: - Public

    /// Refresh installation status by checking filesystem.
    private func refreshStatus() {
        if findWhisperBinary() != nil, modelExists() {
            status = .installed
            syncPreferences(replaceSelection: false)
        } else {
            status = .notInstalled
        }
    }

    /// Run full installation: Homebrew install + model download.
    func install() async {
        // Guard against double-tap
        switch status {
        case .installing, .downloading: return
        default: break
        }

        // Step 1: Check/install whisper-cli via Homebrew
        if findWhisperBinary() == nil {
            guard let brewPath = findBrew() else {
                status = .failed(message: L10n.homebrewNotFound)
                return
            }

            status = .installing(step: L10n.installingWhisperViaBrew)

            let success = await runBrew(brewPath: brewPath)
            if !success {
                // status already set by runBrew
                return
            }
        }

        // Step 2: Download model if not present
        if !modelExists() {
            status = .downloading(progress: 0)
            let success = await downloadModel()
            if !success {
                return
            }
        }

        if findWhisperBinary() != nil, modelExists() {
            removeRetiredAutoInstalledModel()
            syncPreferences(replaceSelection: true)
            status = .installed
        } else {
            status = .failed(message: L10n.installFinishedFilesMissing)
        }
    }

    /// Cancel in-progress download.
    func cancel() {
        guard let downloadTask else { return }
        downloadID = nil
        downloadTask.cancel()
        self.downloadTask = nil
        status = .notInstalled
    }

    // MARK: - Binary detection

    private func findBrew() -> String? {
        brewPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func findWhisperBinary() -> String? {
        // Check managed path first, then system Homebrew paths
        whisperPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: - Model

    private func modelPath() -> URL {
        modelsDir.appendingPathComponent(defaultModelName)
    }

    private func modelExists() -> Bool {
        let path = modelPath().path
        guard (try? modelPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return false }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
        return size >= LocalWhisperModelArtifact.minimumBytes
    }

    /// Deletes the previous one-click model only after the current default is on disk.
    /// Custom paths outside `modelsDir` are left alone.
    private func removeRetiredAutoInstalledModel() {
        let retired = modelsDir.appendingPathComponent(LocalWhisperModelArtifact.retiredFileName)
        guard (try? retired.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return }
        try? FileManager.default.removeItem(at: retired)
    }

    // MARK: - Homebrew install

    private func runBrew(brewPath: String) async -> Bool {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: brewPath)
            process.arguments = ["install", "whisper-cpp"]
            process.environment = ProcessInfo.processInfo.environment

            // Drain pipes asynchronously to prevent buffer-full deadlock.
            let stderrPipe = Pipe()
            let stderrBuffer = DataBuffer()
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty { stderrBuffer.append(data) }
            }
            process.standardError = stderrPipe

            let stdoutPipe = Pipe()
            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                // Read and discard stdout to prevent pipe buffer from filling
                _ = handle.availableData
            }
            process.standardOutput = stdoutPipe

            // Set termination handler BEFORE run() to avoid race
            // if the process exits very quickly.
            process.terminationHandler = { proc in
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                let success = proc.terminationStatus == 0
                if !success {
                    let errData = stderrBuffer.snapshot()
                    let errStr = String(decoding: errData, as: UTF8.self)
                    let truncated = errStr.count > 300 ? String(errStr.prefix(300)) + "..." : errStr
                    Task { @MainActor in
                        self.status = .failed(message: "brew install whisper-cpp failed: \(truncated)")
                    }
                }
                continuation.resume(returning: success)
            }

            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                Task { @MainActor in
                    self.status = .failed(message: "brew install failed: \(error.localizedDescription)")
                }
                continuation.resume(returning: false)
            }
        }
    }

    // MARK: - Model download

    private func downloadModel() async -> Bool {
        do {
            try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)
        } catch {
            status = .failed(message: "Cannot create models directory: \(error.localizedDescription)")
            return false
        }

        let destination = modelPath()

        let id = UUID()
        downloadID = id
        return await withCheckedContinuation { continuation in
            let delegate = DownloadDelegate(
                destination: destination,
                onProgress: { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.downloadID == id else { return }
                        self.status = .downloading(progress: progress)
                    }
                },
                onComplete: { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.downloadID == id else {
                            continuation.resume(returning: false)
                            return
                        }
                        self.downloadTask = nil
                        self.downloadID = nil
                        if let error { self.status = .failed(message: error.localizedDescription) }
                        continuation.resume(returning: error == nil)
                    }
                }
            )
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: LocalWhisperModelArtifact.downloadURL)
            self.downloadTask = task
            task.resume()
            session.finishTasksAndInvalidate()
        }
    }

    // MARK: - Preferences sync

    private func syncPreferences(replaceSelection: Bool) {
        // Opening Settings refreshes the managed install, while an explicit
        // installation selects it. Respect paths chosen in the manual picker.
        if let binary = findWhisperBinary(), replaceSelection || Preferences.localWhisperBinaryPath.isEmpty {
            UserDefaults.standard.set(binary, forKey: Preferences.Key.localWhisperBinaryPath)
        }
        let model = modelPath().path
        let selected = Preferences.localWhisperModelPath
        let retired = modelsDir.appendingPathComponent(LocalWhisperModelArtifact.retiredFileName).path
        if FileManager.default.fileExists(atPath: model), replaceSelection || selected.isEmpty || selected == retired {
            UserDefaults.standard.set(model, forKey: Preferences.Key.localWhisperModelPath)
        }
    }
}

// MARK: - Download delegate

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let destination: URL
    private let onProgress: (Double) -> Void
    // Delegate callbacks run on a serial queue. Only didCompleteWithError
    // resumes the continuation, including cancellation during validation.
    private var downloadResult: Result<Void, Error>?
    private let onComplete: (Error?) -> Void

    init(destination: URL, onProgress: @escaping (Double) -> Void, onComplete: @escaping (Error?) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        downloadResult = Result {
            guard let http = downloadTask.response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size >= LocalWhisperModelArtifact.minimumBytes,
                  try LocalWhisperModelArtifact.sha1Hex(of: location) == LocalWhisperModelArtifact.sha1Hex
            else { throw URLError(.cannotDecodeContentData) }
            guard downloadTask.state != .canceling else { throw URLError(.cancelled) }
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: location)
            } else {
                try FileManager.default.moveItem(at: location, to: destination)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        onProgress(progress)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { onComplete(error); return }
        switch downloadResult {
        case .success: onComplete(nil)
        case .failure(let failure): onComplete(failure)
        case nil: onComplete(URLError(.cannotCreateFile))
        }
    }
}

/// Pinned one-click whisper.cpp artifact. SHA-1 matches ggerganov/whisper.cpp model table.
private enum LocalWhisperModelArtifact {
    static let fileName = "ggml-large-v3-turbo-q8_0.bin"
    static let downloadURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(fileName)")!
    static let retiredFileName = "ggml-base.bin"
    /// Floor under the advertised 834 MiB; HTML error pages fail this before SHA-1.
    static let minimumBytes: Int64 = 700_000_000
    static let sha1Hex = "01bf15bedffe9f39d65c1b6ff9b687ea91f59e0e"

    static func sha1Hex(of url: URL) throws -> String {
        var hasher = Insecure.SHA1()
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
