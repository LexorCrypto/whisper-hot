import AVFoundation
import Foundation
import os

/// Owns the WAV for one take, including any microphone changes within it.
/// Only writerQueue accesses file after initialization.
final class RecordingOutput: @unchecked Sendable {
    let url: URL
    let tapGroup = DispatchGroup()
    let writerQueue: DispatchQueue
    let rms = OSAllocatedUnfairLock<Float>(initialState: 0)
    private let firstError = OSAllocatedUnfairLock<String?>(initialState: nil)
    private var file: AVAudioFile?

    init(file: AVAudioFile) {
        self.file = file
        url = file.url
        writerQueue = DispatchQueue(label: "WhisperHot.audio.writer.\(url.lastPathComponent)", qos: .userInitiated)
    }

    func recordError(_ reason: String) {
        firstError.withLock {
            if $0 == nil { $0 = reason }
        }
    }

    func write(_ buffer: AVAudioPCMBuffer, onError: @escaping (String) -> Void) {
        writerQueue.async {
            guard let file = self.file else { return }
            do {
                try file.write(from: buffer)
            } catch {
                let message = error.localizedDescription
                self.recordError(message)
                onError(message)
            }
        }
    }

    /// A stopped engine can still own a queued callback. The recorder has
    /// already detached the take, so only taps already inside can enqueue
    /// writes. They enqueue before leaving the group. A final block on the same
    /// serial queue closes the WAV header after those writes.
    @MainActor
    func finish(
        timeout: DispatchTimeInterval = .seconds(2),
        stoppingEngine: @escaping () -> Void,
        completion: @escaping @MainActor (Result<URL, Error>) -> Void
    ) {
        let pending = StopCompletion(completion)
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.main.asyncAfter(deadline: deadline) {
            pending.resolve(.failure(AudioError.recordingStopTimedOut))
        }
        DispatchQueue.global(qos: .userInitiated).async {
            stoppingEngine()
            guard self.tapGroup.wait(timeout: deadline) == .success, DispatchTime.now() < deadline else { return }
            self.writerQueue.async {
                self.file = nil
                guard DispatchTime.now() < deadline else { return }
                let result: Result<URL, Error>
                if let reason = self.firstError.withLock({ $0 }) {
                    result = .failure(AudioError.incompleteRecording(reason))
                } else {
                    result = .success(self.url)
                }
                DispatchQueue.main.async { pending.resolve(result) }
            }
        }
    }

    /// Both the deadline and successful drain arrive on main. Drop the
    /// callback after the winner so a stuck tap cannot retain a controller.
    @MainActor
    private final class StopCompletion {
        private var callback: (@MainActor (Result<URL, Error>) -> Void)?

        init(_ callback: @escaping @MainActor (Result<URL, Error>) -> Void) {
            self.callback = callback
        }

        func resolve(_ result: Result<URL, Error>) {
            let block = callback
            callback = nil
            block?(result)
        }
    }
}
