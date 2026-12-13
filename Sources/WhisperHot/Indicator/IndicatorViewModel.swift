import Combine
import Foundation

/// Drives the recording indicator UI with periodic snapshots of the recorder's
/// current RMS level and elapsed time. SwiftUI views observe the published
/// fields and redraw on every tick.
@MainActor
final class IndicatorViewModel: ObservableObject {
    enum Mode { case idle, recording, transcribing }

    @Published private(set) var rms: Float = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var mode: Mode = .idle

    /// Where the finished transcript will land — the localized name of the
    /// app that was frontmost at record start, or a clipboard label when
    /// auto-paste is off / there is no valid target. Rendered by the views.
    @Published private(set) var destination: String?

    private let rmsProvider: () -> Float
    private var timer: Timer?
    /// Exposed for TimelineView-based indicators that compute phase
    /// relative to recording start rather than absolute wall clock.
    private var startDate: Date?

    /// Tick frequency for the UI refresh loop. 20 Hz is smooth enough for a
    /// pulsing dot and a waveform without burning battery. We also set
    /// `tolerance` below so AppKit can coalesce wakeups with other timers.
    private let tickInterval: TimeInterval = 1.0 / 20.0

    init(rmsProvider: @escaping () -> Float) {
        self.rmsProvider = rmsProvider
    }

    deinit {
        timer?.invalidate()
    }

    func start(destination: String? = nil) {
        timer?.invalidate()
        startDate = Date()
        rms = 0
        elapsed = 0
        mode = .recording
        self.destination = destination

        let t = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        // Let AppKit coalesce wakeups with other timers; we do not need
        // strict 20 Hz jitter for a pulsing dot.
        t.tolerance = tickInterval / 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Switch to transcribing mode: keep the panel visible with a
    /// waiting animation but stop reading RMS from the microphone.
    func startTranscribing() {
        if mode == .recording, let startDate { elapsed = Date().timeIntervalSince(startDate) }
        mode = .transcribing
        rms = 0
        timer?.invalidate()
        timer = nil
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        startDate = nil
        mode = .idle
        rms = 0
        elapsed = 0
        destination = nil
    }

    /// Map about -60…0 dBFS across the meter. Quiet speech is visible and
    /// louder voices retain headroom above the old linear cutoff (0.2 RMS).
    var level: Double {
        guard rms.isFinite, rms > 0 else { return 0 }
        return max(0, min(1, (20 * log10(Double(rms)) + 60) / 60))
    }

    var elapsedLabel: String {
        let seconds = max(0, Int(elapsed))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    var statusLabel: String {
        mode == .transcribing ? L10n.mainStatusTranscribing : L10n.mainStatusRecording
    }

    private func tick() {
        if mode == .recording {
            rms = rmsProvider()
        }
        // In transcribing mode rms stays 0 — the view draws a waiting animation instead
        if let startDate {
            elapsed = Date().timeIntervalSince(startDate)
        }
    }
}
