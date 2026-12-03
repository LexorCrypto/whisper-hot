import Foundation

/// Session-only retry handle. A manual wipe or an expired retention window
/// invalidates the action before the recording can be opened again.
struct FailedDictation {
    let url: URL

    func isAvailable(retention: AudioRetention, now: Date = Date()) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let modified = attributes[.modificationDate] as? Date else { return false }
        guard let maxAge = retention.sweepMaxAgeSeconds else { return true }
        return now.timeIntervalSince(modified) < maxAge
    }
}
