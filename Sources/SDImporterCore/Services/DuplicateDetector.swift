import CryptoKit
import Foundation

public final class DuplicateDetector {
    private static let sampleByteCount = 65_536 // 64 KB head + 64 KB tail
    private let historyURL: URL
    private let fileManager: FileManager
    private var knownFingerprints: Set<String> = []
    private let lock = NSLock()

    public init(
        historyURL: URL = DuplicateDetector.defaultHistoryURL(),
        fileManager: FileManager = .default
    ) {
        self.historyURL = historyURL
        self.fileManager = fileManager
        loadHistory()
    }

    public static func defaultHistoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("SDImporter", isDirectory: true)
            .appendingPathComponent("import-history.json")
    }

    public static func computeFingerprint(for url: URL, fileSize: Int64) -> String {
        var hasher = SHA256()
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }

            if let headData = try? handle.read(upToCount: sampleByteCount) {
                hasher.update(data: headData)
            }

            if fileSize > Int64(sampleByteCount) {
                let tailOffset = UInt64(max(0, fileSize - Int64(sampleByteCount)))
                if (try? handle.seek(toOffset: tailOffset)) != nil,
                   let tailData = try? handle.read(upToCount: sampleByteCount) {
                    hasher.update(data: tailData)
                }
            }
        }

        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return "\(url.lastPathComponent.lowercased())|\(fileSize)|\(digest)"
    }

    public func isDuplicate(_ fingerprint: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return knownFingerprints.contains(fingerprint)
    }

    public func markImported(_ fingerprint: String) {
        lock.lock()
        knownFingerprints.insert(fingerprint)
        let snapshot = Array(knownFingerprints).sorted()
        lock.unlock()
        persist(snapshot)
    }

    public func markImportedBatch(_ fingerprints: [String]) {
        guard !fingerprints.isEmpty else { return }
        lock.lock()
        for fp in fingerprints {
            knownFingerprints.insert(fp)
        }
        let snapshot = Array(knownFingerprints).sorted()
        lock.unlock()
        persist(snapshot)
    }

    public func clearHistory() {
        lock.lock()
        knownFingerprints.removeAll()
        lock.unlock()
        try? fileManager.removeItem(at: historyURL)
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return knownFingerprints.count
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        knownFingerprints = Set(decoded)
    }

    private func persist(_ fingerprints: [String]) {
        let dir = historyURL.deletingLastPathComponent()
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(fingerprints) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }
}
