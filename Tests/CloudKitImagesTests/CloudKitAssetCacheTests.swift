import CloudKit
import Foundation
import Synchronization
import Testing
@testable import CloudKitImages

struct CloudKitAssetCacheTests {
    private let subdirectory = "CloudKitImagesTests-\(UUID().uuidString)"

    private func record(withAsset: Bool) throws -> CKRecord {
        let record = CKRecord(recordType: "Car", recordID: CKRecord.ID(recordName: UUID().uuidString))
        if withAsset {
            let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
            try Data("photo".utf8).write(to: file)
            record["image"] = CKAsset(fileURL: file)
        }
        return record
    }

    @Test
    func assetIsCopiedToAStableFile() throws {
        // Given
        let record = try record(withAsset: true)
        let source = try #require((record["image"] as? CKAsset)?.fileURL)

        // When
        let first = try #require(CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: subdirectory))
        try FileManager.default.removeItem(at: source)
        let second = CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: subdirectory)

        // Then
        #expect(first != source)
        #expect(second == first)
        #expect(try Data(contentsOf: first) == Data("photo".utf8))
    }

    @Test
    func simultaneousCopiesShareOneStableFile() throws {
        // Given
        let record = try record(withAsset: true)
        let source = try #require((record["image"] as? CKAsset)?.fileURL)
        try Data(count: 2_000_000).write(to: source)
        let subdirectory = subdirectory
        let urls = Mutex<[URL?]>([])

        // When
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            let url = CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: subdirectory)
            urls.withLock { $0.append(url) }
        }

        // Then
        let directory = try #require(urls.withLock { $0.first ?? nil }).deletingLastPathComponent()
        #expect(Set(urls.withLock { $0 }).count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 1)
    }

    @Test
    func recordWithoutAssetHasNoFile() throws {
        // Given
        let record = try record(withAsset: false)

        // When
        let url = CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: subdirectory)

        // Then
        #expect(url == nil)
    }

    @Test
    func storedAssetIsNoLongerNeeded() throws {
        // Given
        let record = try record(withAsset: true)
        let neededBefore = CloudKitAssetCache.needsAsset(for: record, subdirectory: subdirectory)

        // When
        CloudKitAssetCache.store(record, assetKey: "image", subdirectory: subdirectory)

        // Then
        #expect(neededBefore)
        #expect(!CloudKitAssetCache.needsAsset(for: record, subdirectory: subdirectory))
    }

    @Test
    func recordWithoutAssetIsRememberedAsEmpty() throws {
        // Given
        let record = try record(withAsset: false)

        // When
        CloudKitAssetCache.store(record, assetKey: "image", subdirectory: subdirectory)

        // Then
        #expect(!CloudKitAssetCache.needsAsset(for: record, subdirectory: subdirectory))
    }

    @Test
    func removeAllDeletesTheFolder() throws {
        // Given
        let record = try record(withAsset: true)
        let file = try #require(CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: subdirectory))

        // When
        CloudKitAssetCache.removeAll(in: subdirectory)

        // Then
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(CloudKitAssetCache.needsAsset(for: record, subdirectory: subdirectory))
    }

    @Test
    func removeAllKeepsOtherFolders() throws {
        // Given
        let other = "CloudKitImagesTests-\(UUID().uuidString)"
        let record = try record(withAsset: false)
        CloudKitAssetCache.store(record, assetKey: "image", subdirectory: other)

        // When
        CloudKitAssetCache.removeAll(in: subdirectory)

        // Then
        #expect(!CloudKitAssetCache.needsAsset(for: record, subdirectory: other))
    }

    @Test
    func newVersionReplacesTheOldFile() {
        // Given
        let old = CloudKitAssetCache.fileName(recordName: "Car_1", changeTag: "a1")
        let new = CloudKitAssetCache.fileName(recordName: "Car_1", changeTag: "b2")
        let other = CloudKitAssetCache.fileName(recordName: "Car_2", changeTag: "a1")

        // When
        let oldIsStale = CloudKitAssetCache.isStaleSibling(old, ofRecord: "Car_1", keeping: new)
        let otherIsStale = CloudKitAssetCache.isStaleSibling(other, ofRecord: "Car_1", keeping: new)

        // Then
        #expect(old != new)
        #expect(oldIsStale)
        #expect(!otherIsStale)
    }
}
