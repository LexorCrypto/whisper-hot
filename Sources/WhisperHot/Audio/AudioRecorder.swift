import AVFoundation
import Foundation
import os

final class AudioRecorder: NSObject {
    private struct ActiveSession: @unchecked Sendable {
        let id: UInt64
        let converter: AVAudioConverter
        let inputFormat: AVAudioFormat
        /// Device migration shares this output. A new take owns a fresh
        /// file, writer queue and tap group.
        let output: RecordingOutput
    }

    /// Monotonic counter for session IDs. Main-thread only; incremented in
    /// `startRecording()` before publishing the new `ActiveSession` into
    /// `sessionLock`.
    private var sessionCounter: UInt64 = 0

    /// Main-thread only.
    private(set) var isRecording = false

    /// Thread-safe snapshot of the most recent RMS value sampled from the tap.
    var currentRMS: Float {
        sessionLock.withLock { $0?.output }?.rms.withLock { $0 } ?? 0
    }

    /// Fired on the main queue when recording stops unexpectedly (config change, error).
    var onAutoStop: (() -> Void)?

    /// Fired on the main queue when a tap/write error occurs during recording.
    /// The recording continues but the audio may be incomplete.
    var onRecordingError: ((String) -> Void)?

    /// Rebuilt on every `startRecording()` and on every in-recording HAL
    /// topology change. `AVAudioEngine` on macOS sits on a private
    /// `CADefaultDeviceAggregate-*` that wraps **both** default input and
    /// default output, so AirPlay / screen mirroring (output → TV) poisons
    /// a live engine even when the microphone id is unchanged.
    private var engine: AVAudioEngine?
    private var inputTap = RecordingTap()
    /// True while a device switch is in flight (notification seen, engine not
    /// yet re-bound). Coalesces the burst of configuration-change
    /// notifications a single Bluetooth connect produces.
    private var isSwitchingDevice = false

    /// Bumped by every recording-lifecycle transition and by each new switch
    /// sequence; a queued retry that no longer matches is dropped.
    private var deviceSwitchGeneration: UInt64 = 0

    /// A Bluetooth input is not usable the instant the notification arrives:
    /// the device appears, the profile negotiates, and only then does the HAL
    /// report a non-zero format. Retry on a short cadence instead of giving up
    /// on the first zero-rate reading.
    private static let deviceSwitchRetryDelay: TimeInterval = 0.15
    private static let deviceSwitchMaxAttempts = 10

    /// Upper bound on waiting for in-flight tap callbacks during a device
    /// switch. Exceeding it means a callback is wedged, and the WAV must not
    /// then be handed to a second tap.
    private static let tapDrainTimeout: DispatchTimeInterval = .milliseconds(500)

    // OSAllocatedUnfairLock is the canonical macOS fast lock with priority inheritance.
    // Safe for the real-time audio thread: no stalls from priority inversion the way
    // pthread_mutex / NSLock could cause.
    private let sessionLock = OSAllocatedUnfairLock<ActiveSession?>(initialState: nil)
    private var configurationObserver: NSObjectProtocol?

    private let outputFormat: AVAudioFormat = {
        AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        )!
    }()

    deinit {
        inputTap.detach()?()
        engine?.stop()
        removeConfigurationObserver()
    }

    // MARK: - Lifecycle (main thread only)

    func startRecording() throws -> URL {
        dispatchPrecondition(condition: .onQueue(.main))

        guard !isRecording else {
            throw AudioError.alreadyRecording
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AudioError.microphoneAccessDenied
        }

        invalidatePendingDeviceSwitch()
        // Fresh engine every take: screen mirroring / AirPlay rewires the
        // HAL aggregate without changing the default input device id, and
        // there is no configuration observer while idle.
        let engine = rebuildEngine()

        let url = try Self.makeOutputURL()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard Self.isUsableFormat(inputFormat) else {
            try? FileManager.default.removeItem(at: url)
            throw AudioError.invalidInputFormat
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            try? FileManager.default.removeItem(at: url)
            throw AudioError.converterUnavailable
        }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(
                forWriting: url,
                settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 16_000.0,
                    AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ],
                commonFormat: .pcmFormatInt16,
                interleaved: true
            )
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }

        sessionCounter &+= 1
        let newSession = ActiveSession(
            id: sessionCounter,
            converter: converter,
            inputFormat: inputFormat,
            output: RecordingOutput(file: file)
        )

        sessionLock.withLock { $0 = newSession }

        // The tap closure captures the session strongly so that even if a
        // later `resetAfterWake()` (or successor `startRecording()`) clears
        // the lock-protected slot, an in-flight callback still has its own
        // session and writes to its own audioFile via its own writerQueue.
        // No leakage into the next session's WAV.
        inputTap.install(on: inputNode, format: inputFormat) { [weak self, session = newSession] buffer, _ in
            self?.processTapBuffer(buffer, session: session)
        }

        installConfigurationObserver()

        do {
            try engine.start()
        } catch {
            sessionLock.withLock { $0 = nil }
            discardEngine()
            // Unlink this failed take. Any write already in flight only owns
            // the old descriptor and cannot write into a subsequent take.
            try? FileManager.default.removeItem(at: url)
            throw AudioError.engineStartFailed(underlying: error)
        }

        isRecording = true
        return url
    }

    /// Detaches the take synchronously. Only a successfully closed WAV is
    /// delivered to the caller. The retired engine never touches a new take.
    @MainActor
    func stopRecording(completion: @escaping @MainActor (Result<URL, Error>) -> Void) {
        guard isRecording else {
            completion(.failure(AudioError.notRecording))
            return
        }

        invalidatePendingDeviceSwitch()
        removeConfigurationObserver()
        let retired = engine
        engine = nil
        let finished = sessionLock.withLock { slot in
            let captured = slot
            slot = nil
            return captured
        }
        isRecording = false

        guard let finished, let retired else {
            completion(.failure(AudioError.notRecording))
            return
        }
        let removeTap = inputTap.detach()
        finished.output.finish(stoppingEngine: {
            removeTap?()
            retired.stop()
        }, completion: completion)
    }

    // MARK: - Tap processing (real-time audio thread)

    private func processTapBuffer(_ buffer: AVAudioPCMBuffer, session: ActiveSession) {
        session.output.tapGroup.enter()
        defer { session.output.tapGroup.leave() }

        // A callback that was queued by AVAudioEngine BEFORE removeTap can
        // still fire after `stopRecording()` (or `resetAfterWake()`) has
        // already cleared the slot. If we let those late callbacks write
        // through, they would append to a WAV that the caller has already
        // handed off to transcription — corrupting the file mid-read or
        // landing data after the drain marker that `stopRecording()`
        // explicitly waited on. Bail before doing any work, including
        // RMS updates and writer-queue enqueues.
        let isLive = sessionLock.withLock { $0?.id == session.id }
        guard isLive else { return }

        let rms = Self.computeRMS(buffer: buffer)
        session.output.rms.withLock { $0 = rms }

        let ratio = outputFormat.sampleRate / session.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
            reportFailure(L10n.audioBufferUnavailable, in: session)
            return
        }

        var inputConsumed = false
        var error: NSError?
        let status = session.converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if inputConsumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard status != .error, error == nil else {
            NSLog("WhisperHot: converter error")
            let msg = error?.localizedDescription ?? "unknown converter error"
            reportFailure(msg, in: session)
            return
        }

        session.output.write(outBuffer) { [weak self] message in
            self?.notifyRecordingError(message, in: session)
        }
    }

    private func reportFailure(_ message: String, in session: ActiveSession) {
        session.output.recordError(message)
        notifyRecordingError(message, in: session)
    }

    private func notifyRecordingError(_ message: String, in session: ActiveSession) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sessionLock.withLock({ $0?.output === session.output }) else { return }
            self.onRecordingError?(message)
        }
    }

    // MARK: - Sleep / wake and device-switch recovery

    /// Abandon the current take without waiting for the engine, taps or disk.
    /// Outstanding writes still belong to its own WAV and retention policy.
    func resetAfterWake() {
        dispatchPrecondition(condition: .onQueue(.main))
        invalidatePendingDeviceSwitch()
        let captured: ActiveSession? = sessionLock.withLock { slot in
            let prior = slot
            slot = nil
            return prior
        }
        isRecording = false
        discardEngine()
        if let url = captured?.output.url {
            NSLog("WhisperHot: audio recorder reset, orphaned WAV %@", url.path)
        }
    }

    // MARK: - Configuration observer

    private func installConfigurationObserver() {
        // Idempotent: a device switch that reuses the engine calls this again,
        // and overwriting the token without unregistering would leak an
        // observer that keeps handling later notifications.
        removeConfigurationObserver()
        guard let engine else { return }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self, weak engine] _ in
            guard let self, let engine, self.engine === engine else { return }
            self.handleConfigurationChange()
        }
    }

    /// `.AVAudioEngineConfigurationChange` fires whenever the HAL topology
    /// under the engine moves: AirPods connecting or disconnecting, a USB
    /// interface arriving, the user picking another input in System Settings,
    /// the current device renegotiating its sample rate, **or AirPlay /
    /// screen mirroring stealing the default output**.
    ///
    /// This used to tear the take down and report an auto-stop, which made
    /// AirPods unusable in two compounding ways: putting them on killed the
    /// recording, and the engine stayed bound to the input device that had
    /// just disappeared, so every subsequent `startRecording()` failed too —
    /// the only way out was quitting and relaunching the app. The same class
    /// of stall shows up when mirroring to a TV: output moves, the aggregate
    /// dies, input id stays put. Now we keep the take alive when recording,
    /// and we throw the engine away on the next start when idle.
    private func handleConfigurationChange() {
        dispatchPrecondition(condition: .onQueue(.main))
        // Also covers a notification landing while the user presses stop:
        // no active recording, nothing to migrate (was tech-debt item F027).
        guard isRecording else { return }
        // A single Bluetooth connect emits several of these in a row.
        guard !isSwitchingDevice else { return }

        deviceSwitchGeneration &+= 1
        isSwitchingDevice = true
        NSLog("WhisperHot: audio configuration changed; rebinding input device")

        // Detach right away — the old device may already be gone, and we do
        // not want its half-formed buffers landing in the WAV.
        inputTap.detach()?()
        engine?.stop()
        attemptDeviceSwitch(attempt: 0, generation: deviceSwitchGeneration)
    }

    private func attemptDeviceSwitch(attempt: Int, generation: UInt64) {
        dispatchPrecondition(condition: .onQueue(.main))
        // A stop / start / reset happened while this retry sat in the queue:
        // that newer lifecycle event owns the engine now.
        guard generation == deviceSwitchGeneration else { return }
        guard isRecording else {
            isSwitchingDevice = false
            return
        }

        do {
            try rebindActiveSessionToCurrentDevice()
            isSwitchingDevice = false
            NSLog("WhisperHot: recording resumed on the current input device (attempt \(attempt + 1))")
        } catch AudioError.tapDrainTimedOut {
            // Terminal, never retried. A wedged tap callback does not unwedge,
            // and every retry would re-enter the bounded drain wait on the main
            // thread — `deviceSwitchMaxAttempts * tapDrainTimeout` of frozen
            // menu bar, which is the exact stall the timeout exists to prevent.
            abandonSwitch(reason: "tap callbacks wedged")
        } catch {
            guard attempt + 1 < Self.deviceSwitchMaxAttempts else {
                abandonSwitch(reason: error.localizedDescription)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.deviceSwitchRetryDelay) { [weak self] in
                self?.attemptDeviceSwitch(attempt: attempt + 1, generation: generation)
            }
        }
    }

    /// Gives up on migrating the take to the new device. Uses the
    /// non-blocking teardown, never `stopRecording()`.
    private func abandonSwitch(reason: String) {
        dispatchPrecondition(condition: .onQueue(.main))
        isSwitchingDevice = false
        NSLog("WhisperHot: device switch failed (\(reason)); abandoning recording")
        resetAfterWake()
        onAutoStop?()
    }

    /// Moves the in-flight recording onto the current default input device
    /// without closing the WAV.
    ///
    /// The successor session keeps the same `audioFile`, `outputURL`,
    /// `writerQueue` and `tapGroup` — it is the same take, so its writes must
    /// stay ordered behind the previous ones on the one serial queue — and
    /// takes a new id, input format and converter for the new device.
    ///
    /// Three phases, and the live session is touched BEFORE the last fallible
    /// step — do not shorten this to "everything fallible runs first", which
    /// is what an earlier version of this comment claimed and an audit caught.
    /// **A:** rebuild the engine, read the format, build the converter — a
    /// failure here leaves the live session untouched. **B:** clear the slot,
    /// then drain the old `tapGroup` under `tapDrainTimeout`; on timeout the
    /// original session is put back. **C:** publish the successor, install the
    /// tap, start the engine; if the start fails the successor deliberately
    /// stays in the slot, because it owns the same WAV and the retry resumes
    /// the same take from there. No retry path loses the take, and one
    /// `AVAudioFile` is never handed to two writers at once.
    private func rebindActiveSessionToCurrentDevice() throws {
        guard let current = sessionLock.withLock({ $0 }) else {
            throw AudioError.notRecording
        }

        let engine = rebuildEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard Self.isUsableFormat(inputFormat) else {
            throw AudioError.invalidInputFormat
        }
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw AudioError.converterUnavailable
        }

        // Take the old session off the air — in-flight taps bail on the id
        // check — then let any callback already inside `processTapBuffer`
        // finish. The engine is stopped and untapped by now, so this returns
        // immediately unless a callback is genuinely wedged; in that case we
        // must not hand its AVAudioFile to a second tap.
        sessionLock.withLock { $0 = nil }
        guard current.output.tapGroup.wait(timeout: .now() + Self.tapDrainTimeout) == .success else {
            sessionLock.withLock { $0 = current }
            throw AudioError.tapDrainTimedOut
        }

        sessionCounter &+= 1
        let successor = ActiveSession(
            id: sessionCounter,
            converter: converter,
            inputFormat: inputFormat,
            output: current.output
        )
        sessionLock.withLock { $0 = successor }

        inputTap.install(on: inputNode, format: inputFormat) { [weak self, session = successor] buffer, _ in
            self?.processTapBuffer(buffer, session: session)
        }
        installConfigurationObserver()

        do {
            try engine.start()
        } catch {
            // `successor` stays in the slot: it owns the same WAV as `current`,
            // so the next retry picks the take up from exactly here.
            inputTap.detach()?()
            removeConfigurationObserver()
            throw AudioError.engineStartFailed(underlying: error)
        }
    }

    /// Cancels any queued device-switch retry. Every recording-lifecycle
    /// transition calls this, so a retry scheduled for a finished take can
    /// never reach into its successor.
    private func invalidatePendingDeviceSwitch() {
        deviceSwitchGeneration &+= 1
        isSwitchingDevice = false
    }

    private func removeConfigurationObserver() {
        if let obs = configurationObserver {
            NotificationCenter.default.removeObserver(obs)
            configurationObserver = nil
        }
    }

    // MARK: - Input device binding

    /// Tears the current engine down and replaces it with a fresh instance,
    /// which resolves the default input and output devices anew.
    ///
    /// We do not ask the engine which device it is on: `AVAudioEngine` on
    /// macOS drives a private `CADefaultDeviceAggregate-*` wrapping both
    /// default input and default output, so `inputNode.auAudioUnit.deviceID`
    /// is the aggregate, never the microphone. `setDeviceID(_:)` on a
    /// materialized unit fails with `-10851`. A fresh engine is the
    /// recovery that also covers AirPlay / screen mirroring, which moves
    /// output without changing the input device id.
    private func rebuildEngine() -> AVAudioEngine {
        removeConfigurationObserver()
        inputTap.detach()?()
        engine?.stop()
        let fresh = AVAudioEngine()
        engine = fresh
        return fresh
    }

    private func discardEngine() {
        removeConfigurationObserver()
        guard let retired = engine else { return }
        engine = nil
        let removeTap = inputTap.detach()
        DispatchQueue.global(qos: .userInitiated).async {
            removeTap?()
            retired.stop()
        }
    }

    private static func isUsableFormat(_ format: AVAudioFormat) -> Bool {
        format.sampleRate > 0 && format.channelCount > 0
    }



    // MARK: - Helpers

    private static func makeOutputURL() throws -> URL {
        let fm = FileManager.default
        let caches = try fm.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = caches.appendingPathComponent("WhisperHot/recordings", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".wav"
        return dir.appendingPathComponent(name)
    }

    private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard buffer.format.commonFormat == .pcmFormatFloat32,
              let channelData = buffer.floatChannelData else {
            return 0
        }
        let channelCount = Int(buffer.format.channelCount)
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0, channelCount > 0 else { return 0 }

        var sum: Float = 0
        for ch in 0..<channelCount {
            let ptr = channelData[ch]
            for i in 0..<frameLength {
                let sample = ptr[i]
                sum += sample * sample
            }
        }
        let meanSquare = sum / Float(frameLength * channelCount)
        return sqrtf(meanSquare)
    }
}

/// Main-thread ownership of the tap on bus zero. During a device switch an
/// engine may exist without a tap (format retry, failed start, or teardown).
/// Detach transfers removal of this particular node to a single caller.
struct RecordingTap {
    private var node: AVAudioNode?

    mutating func install(on node: AVAudioNode, format: AVAudioFormat, block: @escaping AVAudioNodeTapBlock) {
        precondition(self.node == nil)
        node.installTap(onBus: 0, bufferSize: 4096, format: format, block: block)
        self.node = node
    }

    mutating func detach() -> (() -> Void)? {
        guard let node else { return nil }
        self.node = nil
        return { node.removeTap(onBus: 0) }
    }
}
