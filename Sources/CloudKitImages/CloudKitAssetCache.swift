import CloudKit
import Foundation
import Synchronization

// MARK: - CloudKitAssetCache
public nonisolated enum CloudKitAssetCache {
    private static let recordsWithoutAsset = Mutex<Set<String>>([])
    private static let maxDirectorySize = 200_000_000

    public static func stableURL(
        for record: CKRecord,
        assetKey: CKRecord.FieldKey,
        subdirectory: String,
        fileExtension: String = "jpg"
    ) -> URL? {
        let dir = directory(named: subdirectory)
        let fileName = fileName(for: record, fileExtension: fileExtension)
        let destination = dir.appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: destination.path)
            return destination
        }
        guard let asset = record[assetKey] as? CKAsset, let source = asset.fileURL else { return nil }

        let partial = dir.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.copyItem(at: source, to: partial)
            try FileManager.default.moveItem(at: partial, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            return FileManager.default.fileExists(atPath: destination.path) ? destination : source
        }
        evictStale(matching: record.recordID.recordName, keeping: fileName, in: dir)
        scheduleTrim(of: dir)
        return destination
    }

    public static func needsAsset(for record: CKRecord, subdirectory: String, fileExtension: String = "jpg") -> Bool {
        let fileName = fileName(for: record, fileExtension: fileExtension)
        guard !recordsWithoutAsset.withLock({ $0.contains("\(subdirectory)/\(fileName)") }) else { return false }
        return !FileManager.default.fileExists(atPath: directory(named: subdirectory).appendingPathComponent(fileName).path)
    }

    public static func store(_ record: CKRecord, assetKey: CKRecord.FieldKey, subdirectory: String, fileExtension: String = "jpg") {
        guard stableURL(for: record, assetKey: assetKey, subdirectory: subdirectory, fileExtension: fileExtension) == nil else { return }
        _ = recordsWithoutAsset.withLock { $0.insert("\(subdirectory)/\(fileName(for: record, fileExtension: fileExtension))") }
    }

    public static func removeAll(in subdirectory: String) {
        try? FileManager.default.removeItem(at: directory(named: subdirectory))
        recordsWithoutAsset.withLock { $0 = $0.filter { !$0.hasPrefix("\(subdirectory)/") } }
    }

    // MARK: - Naming (pure, testable)
    static func fileName(recordName: String, changeTag: String, fileExtension: String = "jpg") -> String {
        "\(hash(recordName))-\(sanitize(changeTag)).\(fileExtension)"
    }

    static func isStaleSibling(_ entry: String, ofRecord recordName: String, keeping fileName: String) -> Bool {
        entry != fileName && entry.hasPrefix("\(hash(recordName))-")
    }

    private static func fileName(for record: CKRecord, fileExtension: String) -> String {
        fileName(recordName: record.recordID.recordName, changeTag: record.recordChangeTag ?? "v0", fileExtension: fileExtension)
    }

    // MARK: - File system
    private static func directory(named subdirectory: String) -> URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(subdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func evictStale(matching recordName: String, keeping fileName: String, in dir: URL) {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for entry in entries where isStaleSibling(entry, ofRecord: recordName, keeping: fileName) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(entry))
        }
    }

    private static let scheduledTrims = Mutex<Set<URL>>([])

    private static func scheduleTrim(of dir: URL) {
        guard scheduledTrims.withLock({ $0.insert(dir).inserted }) else { return }
        Task.detached(priority: .background) {
            try? await Task.sleep(for: .seconds(2))
            _ = scheduledTrims.withLock { $0.remove(dir) }
            trim(dir)
        }
    }

    private static func trim(_ dir: URL) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
        let newestFirst = files
            .map { file in (file, try? file.resourceValues(forKeys: Set(keys))) }
            .sorted { ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }
        var total = 0
        for (file, values) in newestFirst {
            total += values?.fileSize ?? 0
            if total > maxDirectorySize {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: - Helpers
    private static func hash(_ string: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100000001b3
        }
        return String(format: "%016llx", h)
    }

    private static func sanitize(_ tag: String) -> String {
        String(tag.map { $0.isLetter || $0.isNumber ? $0 : "_" })
    }
}
