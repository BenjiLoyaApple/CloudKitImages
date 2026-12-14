import CloudKit
import Foundation
import Synchronization

// MARK: - CloudKitAssetCache
/// Keeps CloudKit asset files on disk between launches.
///
/// `CKAsset.fileURL` is temporary: CloudKit may delete the file, and the URL changes on every fetch.
/// This cache copies each asset to the Caches folder under a name made from the record ID
/// and its change tag, so the same photo keeps the same URL. When the record changes,
/// the new photo gets a new file and the old one is deleted. A folder over 200 MB loses
/// the files used least recently.
public nonisolated enum CloudKitAssetCache {
    private static let recordsWithoutAsset = Mutex<Set<String>>([])
    private static let maxDirectorySize = 200_000_000

    /// Returns a file for the record's asset that stays between launches.
    ///
    /// Call it when you read the record. If the file is already on disk, it's returned without
    /// looking at the asset, so the record can be fetched without it.
    ///
    /// - Parameters:
    ///   - record: The record that holds the asset.
    ///   - assetKey: The field the asset is stored in.
    ///   - subdirectory: The folder in Caches to keep the files in, one per kind of photo.
    ///   - fileExtension: The extension of the file name.
    /// - Returns: The file, or `nil` when the record has no asset and no file is on disk.
    ///   If the asset can't be copied, its temporary URL.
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

    /// Tells whether the record's asset still has to be downloaded.
    ///
    /// Use it to fetch only the records whose photo isn't on disk yet,
    /// and fetch the others without the asset field.
    ///
    /// - Returns: `false` when the file is on disk, or when ``store(_:assetKey:subdirectory:fileExtension:)``
    ///   found during this launch that the record has no asset.
    public static func needsAsset(for record: CKRecord, subdirectory: String, fileExtension: String = "jpg") -> Bool {
        let fileName = fileName(for: record, fileExtension: fileExtension)
        guard !recordsWithoutAsset.withLock({ $0.contains("\(subdirectory)/\(fileName)") }) else { return false }
        return !FileManager.default.fileExists(atPath: directory(named: subdirectory).appendingPathComponent(fileName).path)
    }

    /// Copies the record's asset to disk, or remembers that the record has none.
    ///
    /// Call it for records fetched with the asset field. After it,
    /// ``needsAsset(for:subdirectory:fileExtension:)`` returns `false` for the record.
    public static func store(_ record: CKRecord, assetKey: CKRecord.FieldKey, subdirectory: String, fileExtension: String = "jpg") {
        guard stableURL(for: record, assetKey: assetKey, subdirectory: subdirectory, fileExtension: fileExtension) == nil else { return }
        _ = recordsWithoutAsset.withLock { $0.insert("\(subdirectory)/\(fileName(for: record, fileExtension: fileExtension))") }
    }

    /// Deletes the folder and every file in it.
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
        let total = newestFirst.reduce(0) { $0 + ($1.1?.fileSize ?? 0) }
        guard total > maxDirectorySize else { return }
        var kept = 0
        for (file, values) in newestFirst {
            kept += values?.fileSize ?? 0
            if kept > maxDirectorySize * 7 / 10 {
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
