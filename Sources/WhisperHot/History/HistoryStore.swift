import CryptoKit
import Darwin
import Foundation

/// Newest-first transcripts, stored only when history is enabled.
@MainActor
final class HistoryStore {
    enum HistoryError: LocalizedError {
        case missingKey
        case invalidKey
        case keychainUnavailable(Error)
        case decryptionFailed
        case decodingFailed(Error)

        var errorDescription: String? {
            switch self {
            case .missingKey: return L10n.historyMissingKey
            case .invalidKey: return L10n.historyInvalidKey
            case .keychainUnavailable(let error): return L10n.historyKeychainUnavailable(error.localizedDescription)
            case .decryptionFailed: return L10n.historyDecryptionFailed
            case .decodingFailed(let error): return L10n.historyDecodingFailed(error.localizedDescription)
            }
        }
    }

    private(set) var records: [TranscriptRecord] = []
    private let storageDirectoryOverride: URL?
    private let keychainService: String
    private let retentionDaysProvider: () -> Int
    private let maxEntriesProvider: () -> Int
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(
        storageDirectoryOverride: URL? = nil,
        keychainService: String = Keychain.defaultService,
        retentionDaysProvider: @escaping () -> Int = { Preferences.historyRetentionDays },
        maxEntriesProvider: @escaping () -> Int = { Preferences.historyMaxEntries }
    ) {
        self.storageDirectoryOverride = storageDirectoryOverride
        self.keychainService = keychainService
        self.retentionDaysProvider = retentionDaysProvider
        self.maxEntriesProvider = maxEntriesProvider
    }

    private func storageURL() throws -> URL {
        let directory: URL
        if let storageDirectoryOverride {
            directory = storageDirectoryOverride
        } else {
            directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
                .appendingPathComponent("WhisperHot", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("history.bin")
    }

    func load() throws {
        let snapshot = try read(from: storageURL())
        if snapshot.key == nil {
            // Even before the first successful append, the history UI can
            // explain an invalid existing key. Opening it never creates a key.
            _ = try existingKey()
        }
        records = snapshot.records
    }

    func append(_ record: TranscriptRecord) throws {
        try update(adding: record)
    }

    func pruneNow() throws {
        try update(adding: nil)
    }

    /// Removing the file never changes the history key. unlink deliberately
    /// refuses directories, so Clear cannot recursively delete other files.
    func clear() throws {
        let url = try storageURL()
        if unlink(url.path) != 0 {
            let code = errno
            guard code == ENOENT else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        }
        records = []
    }

    private func update(adding record: TranscriptRecord?) throws {
        let url = try storageURL()
        let snapshot = try read(from: url)
        var next = snapshot.records
        if let record { next.insert(record, at: 0) }
        let retentionDays = retentionDaysProvider()
        if retentionDays > 0 {
            let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
            next.removeAll { $0.createdAt < cutoff }
        }
        next = Array(next.prefix(max(1, maxEntriesProvider())))
        if record != nil || next.count != snapshot.records.count {
            let key = try snapshot.key ?? keyForFirstWrite()
            let sealed = try AES.GCM.seal(encoder.encode(next), using: key)
            guard let ciphertext = sealed.combined else { throw CocoaError(.fileWriteUnknown) }
            try ciphertext.write(to: url, options: .atomic)
        }
        // Publish only after a successful disk operation. A failed reload,
        // append, prune or clear cannot replace the last committed records.
        records = next
    }

    private func read(from url: URL) throws -> (records: [TranscriptRecord], key: SymmetricKey?) {
        let ciphertext: Data
        do {
            ciphertext = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ([], nil)
        }
        guard let key = try existingKey() else { throw HistoryError.missingKey }
        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext), using: key)
        } catch {
            throw HistoryError.decryptionFailed
        }
        do {
            return (try decoder.decode([TranscriptRecord].self, from: plaintext), key)
        } catch {
            throw HistoryError.decodingFailed(error)
        }
    }

    private func existingKey() throws -> SymmetricKey? {
        let data: Data?
        do {
            data = try Keychain.historyKey(service: keychainService)
        } catch {
            throw HistoryError.keychainUnavailable(error)
        }
        return try data.map(validateKey)
    }

    private func keyForFirstWrite() throws -> SymmetricKey {
        if let key = try existingKey() { return key }
        let generated = SymmetricKey(size: .bits256)
        let stored: Data
        do {
            stored = try Keychain.addHistoryKeyIfAbsent(generated.withUnsafeBytes { Data($0) }, service: keychainService)
        } catch {
            throw HistoryError.keychainUnavailable(error)
        }
        return try validateKey(stored)
    }

    private func validateKey(_ data: Data) throws -> SymmetricKey {
        guard data.count == 32 else { throw HistoryError.invalidKey }
        return SymmetricKey(data: data)
    }
}
