import Foundation

/// Deletes orphan WAV files left in the recordings cache directory according
/// to the user's `AudioRetention` policy. Called:
///   - at app launch to clean up stragglers from prior sessions
///   - on app quit to honor `.untilQuit`
///   - per-recording by MenuBarController (`.immediate` success cleanup is
///     done inline after finishTranscription, not through this class)
@MainActor
enum AudioRetentionSweeper {
    /// The WAV file for the in-flight recording (if any). MenuBarController
    /// sets this on start and clears it on finish. The sweep and wipe
    /// helpers below never delete this file, so a user who hits "Wipe all"
    /// while recording cannot corrupt their own live session.
    static var activeRecordingURL: URL?

    /// Absolute path to the recordings directory, or nil if it doesn't exist yet.
    private static var recordingsDirectory: URL? {
        let fm = FileManager.default
        guard let caches = try? fm.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else { return nil }
        let dir = caches.appendingPathComponent("WhisperHot/recordings", isDirectory: true)
        return fm.fileExists(atPath: dir.path) ? dir : nil
    }

    /// Delete files older than the current retention policy's sweep age.
    /// No-op when retention is `.forever` or `.untilQuit`.
    static func sweepStragglers() {
        guard let maxAge = Preferences.audioRetention.sweepMaxAgeSeconds else { return }
        guard let dir = recordingsDirectory else { return }

        removeRecordings(in: dir, olderThan: Date().addingTimeInterval(-maxAge), keeping: activeRecordingURL)
    }

    static func wipeAll(includingActive: Bool = false) {
        guard let dir = recordingsDirectory else { return }
        removeRecordings(in: dir, olderThan: nil, keeping: includingActive ? nil : activeRecordingURL)
    }

    /// The cache may also contain unrelated files or directories. Only the
    /// recorder's UUID-named, regular WAV files belong to this operation.
    static func removeRecordings(in directory: URL, olderThan cutoff: Date?, keeping active: URL?) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let urls = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
              ) else { return }
        for url in urls {
            guard url.pathExtension.lowercased() == "wav",
                  UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  url.standardizedFileURL != active?.standardizedFileURL,
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            if let cutoff {
                guard let modified = values.contentModificationDate, modified <= cutoff else { continue }
            }
            delete(url)
        }
    }

    static func delete(_ url: URL) {
        // unlink cannot recursively remove a directory swapped in after enumeration.
        if unlink(url.path) != 0, errno != ENOENT {
            NSLog("WhisperHot: could not delete cached recording (%d)", errno)
        }
    }
}
