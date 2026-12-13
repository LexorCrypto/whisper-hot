import Foundation

/// Retains a bounded prefix while subprocess pipes continue to drain.
final class DataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storage = Data()
    private var overflow = false

    // The setup UI displays only the beginning of a Homebrew diagnostic.
    init(limit: Int = 4096) { self.limit = limit }

    @discardableResult
    func append(_ chunk: Data) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let remaining = limit - storage.count
        storage.append(chunk.prefix(remaining))
        if chunk.count > remaining { overflow = true }
        return !overflow
    }

    var exceededLimit: Bool {
        lock.lock()
        defer { lock.unlock() }
        return overflow
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
