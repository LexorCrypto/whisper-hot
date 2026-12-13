import Darwin
import Foundation

/// Pipes are drained on independent queues even while a prepared child
/// waits for its WAV. Cancellation closes the pipes even if a wrapper exits early.
final class OfflineCommand: @unchecked Sendable {
    enum Input {
        case file(URL)
        case text(String)
    }

    enum Failure: LocalizedError {
        case exited(Int32)
        case outputLimitExceeded
        case emptyOutput

        var errorDescription: String? {
            switch self {
            case .exited(let code): return "Local command exited with code \(code)."
            case .outputLimitExceeded: return "Local command output exceeded 16 MiB. Check the executable and try a shorter recording."
            case .emptyOutput: return "Local CLI returned empty output"
            }
        }
    }

    // A socket restriction alone still permits handing work to system
    // services. GPU inference needs the Metal compiler and the per-user
    // directory helper to locate its local shader cache.
    private static let profile = """
    (version 1)
    (allow default)
    (deny network*)
    (deny appleevent-send)
    (deny mach-lookup)
    (allow mach-lookup
        (global-name "com.apple.MTLCompilerService")
        (global-name "com.apple.bsd.dirhelper"))
    """

    private let process = Process()
    private let stdin: DispatchIO?
    private let stdout = DataBuffer(limit: 16 * 1024 * 1024)
    private let drains = DispatchGroup()
    private var channels: [DispatchIO] = []
    private let exit = DispatchGroup()
    private let cancellation = NSLock()
    private var didCancel = false
    private let groupID: pid_t
    private let parentHandles: [FileHandle]

    var isRunning: Bool { process.isRunning }

    /// Serialize shutdown with the short launch step, including an unclaimed
    /// warm-up process or a child that's being handed to a transcription task.
    final class Session: @unchecked Sendable {
        static let shared = Session()
        private let lock = NSLock()
        private let children = NSHashTable<OfflineCommand>.weakObjects()
        private var closed = false

        fileprivate func beginLaunch() throws {
            lock.lock()
            if closed {
                lock.unlock()
                throw CancellationError()
            }
        }

        fileprivate func endLaunch(_ child: OfflineCommand?) {
            if let child { children.add(child) }
            lock.unlock()
        }

        func shutdown() {
            lock.lock()
            closed = true
            let active = children.allObjects
            lock.unlock()
            active.forEach { $0.cancel() }
        }
    }

    init(executable: String, arguments: [String], acceptsInput: Bool, session: Session = .shared) throws {
        let input = acceptsInput ? Pipe() : nil
        if let handle = input?.fileHandleForWriting {
            guard fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
                throw POSIXError(.init(rawValue: errno) ?? .EIO)
            }
            stdin = DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor, queue: .global()) { _ in
                try? handle.close()
            }
        } else {
            stdin = nil
        }
        let output = Pipe()
        let errors = Pipe()
        // Keep independent read ends alive to attest group ownership even
        // after EOF; a descriptor number alone can be recycled. Never retain
        // an extra stdin writer, which would prevent normal input EOF.
        parentHandles = [output, errors].compactMap { pipe in
            let fd = fcntl(pipe.fileHandleForReading.fileDescriptor, F_DUPFD_CLOEXEC, 0)
            return fd >= 0 ? FileHandle(fileDescriptor: fd, closeOnDealloc: true) : nil
        }
        // The sole CLI launch path. If the fixed system sandbox is absent or
        // rejects the profile, the requested binary never runs.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        let binaryPath = URL(fileURLWithPath: executable).standardizedFileURL.path
        process.arguments = ["-p", Self.profile, binaryPath] + arguments
        if let input { process.standardInput = input } else { process.standardInput = FileHandle.nullDevice }
        process.standardOutput = output
        process.standardError = errors
        let exit = self.exit
        try session.beginLaunch()
        exit.enter()
        process.terminationHandler = { _ in exit.leave() }
        do { try process.run() }
        catch {
            exit.leave()
            session.endLaunch(nil)
            throw error
        }
        // On macOS Process normally creates a group whose ID is the child
        // PID. A very short-lived wrapper may have exited already.
        let pid = process.processIdentifier
        let actualGroup = getpgid(pid)
        groupID = actualGroup == pid || actualGroup == -1 ? pid : 0
        let transcript = readChannel(output)
        let diagnostics = readChannel(errors)
        channels = [transcript, diagnostics]
        drain(transcript, into: stdout)
        // Custom CLIs may echo input on stderr. Drain without retaining it.
        drain(diagnostics, into: nil)
        session.endLaunch(self)
    }

    private func readChannel(_ pipe: Pipe) -> DispatchIO {
        let handle = pipe.fileHandleForReading
        let channel = DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor, queue: .global()) { _ in
            try? handle.close()
        }
        channel.setLimit(lowWater: 1)
        channel.setLimit(highWater: 64 * 1024)
        return channel
    }

    private func drain(_ channel: DispatchIO, into buffer: DataBuffer?) {
        let drains = self.drains
        drains.enter()
        let queue = DispatchQueue(label: "WhisperHot.local-command.read", qos: .userInitiated)
        channel.read(offset: 0, length: Int.max, queue: queue) { [weak self] done, bytes, _ in
            if let bytes, !bytes.isEmpty, let buffer, !buffer.append(Data(bytes)) {
                self?.cancel()
            }
            if done { drains.leave() }
        }
    }

    func cancel() {
        cancellation.lock()
        guard !didCancel else { cancellation.unlock(); return }
        didCancel = true
        cancellation.unlock()

        let pid = process.processIdentifier
        if groupID > 0, process.isRunning, getpgid(pid) == groupID {
            _ = kill(-groupID, SIGKILL)
        } else if groupID > 0, getpgid(groupID) == -1, errno == ESRCH, groupStillOwnsOurPipe() {
            // The wrapper exited. A live group member still has the peer of
            // one of our pipes, so the saved group belongs to this launch.
            _ = kill(-groupID, SIGKILL)
        } else if process.isRunning, getpgid(pid) >= 0 {
            _ = kill(pid, SIGKILL)
        }

        // Even a fully detached descendant must not keep our caller waiting.
        stdin?.close(flags: .stop)
        for channel in channels { channel.close(flags: .stop) }
    }

    private func groupStillOwnsOurPipe() -> Bool {
        let peers = Set(parentHandles.compactMap { handle in
            Self.pipeInfo(pid: getpid(), fd: handle.fileDescriptor)?.pipe_peerhandle
        }.filter { $0 != 0 })
        guard !peers.isEmpty else { return false }
        let type = UInt32(PROC_PGRP_ONLY)
        let group = UInt32(groupID)
        let capacity = proc_listpids(type, group, nil, 0)
        guard capacity > 0 else { return false }
        var members = [pid_t](repeating: 0, count: Int(capacity) / MemoryLayout<pid_t>.stride)
        let bytes = members.withUnsafeMutableBytes { buffer in
            proc_listpids(type, group, buffer.baseAddress, Int32(buffer.count))
        }
        guard bytes > 0 else { return false }
        return members.prefix(Int(bytes) / MemoryLayout<pid_t>.stride).contains { member in
            member > 0 && (STDIN_FILENO...STDERR_FILENO).contains { fd in
                guard let pipe = Self.pipeInfo(pid: member, fd: fd) else { return false }
                return peers.contains(pipe.pipe_handle)
            }
        }
    }

    private static func pipeInfo(pid: pid_t, fd: Int32) -> pipe_info? {
        guard fd >= 0 else { return nil }
        var info = pipe_fdinfo()
        let size = Int32(MemoryLayout<pipe_fdinfo>.size)
        return proc_pidfdinfo(pid, fd, PROC_PIDFDPIPEINFO, &info, size) == size ? info.pipeinfo : nil
    }

    func output(input: Input? = nil) async throws -> String {
        try await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                if let input, let stdin { try await feed(input, into: stdin) }
                await withCheckedContinuation { continuation in
                    exit.notify(queue: .global()) {
                        self.drains.notify(queue: .global()) { continuation.resume() }
                    }
                }
                try Task.checkCancellation()
                if stdout.exceededLimit { throw Failure.outputLimitExceeded }
                guard process.terminationStatus == 0 else { throw Failure.exited(process.terminationStatus) }
                let text = String(decoding: stdout.snapshot(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw Failure.emptyOutput }
                return text
            } catch {
                cancel()
                try Task.checkCancellation()
                // If stopping a noisy child interrupted a pending stdin write,
                // preserve the output-limit error rather than reporting EPIPE.
                if stdout.exceededLimit { throw Failure.outputLimitExceeded }
                throw error
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func feed(_ input: Input, into channel: DispatchIO) async throws {
        defer { channel.close() } // EOF releases the prepared CLI to decode the WAV.
        switch input {
        case .file(let url):
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            while let bytes = try file.read(upToCount: 128 * 1024), !bytes.isEmpty {
                try await write(bytes, to: channel)
            }
        case .text(let prompt):
            try await write(Data(prompt.utf8), to: channel)
        }
    }

    private func write(_ bytes: Data, to channel: DispatchIO) async throws {
        try Task.checkCancellation()
        let payload = bytes.withUnsafeBytes { DispatchData(bytes: $0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            channel.write(offset: 0, data: payload, queue: .global()) { done, _, code in
                guard done else { return }
                if code == 0 { continuation.resume() }
                else { continuation.resume(throwing: POSIXError(.init(rawValue: code) ?? .EIO)) }
            }
        }
    }
}
