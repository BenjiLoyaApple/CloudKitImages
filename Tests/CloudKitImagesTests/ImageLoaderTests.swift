import Foundation
import Testing
@testable import CloudKitImages

@MainActor
@Suite(.serialized)
struct ImageLoaderTests {
    @Test
    func fileIsDownsampledToMaxPixel() async throws {
        // Given
        let url = try TestImages.file(width: 2000, height: 1000)
        defer { try? FileManager.default.removeItem(at: url) }

        // When
        let image = try #require(await ImageLoader.image(for: url, maxPixel: 200))

        // Then
        let cgImage = try #require(image.cgImage)
        #expect(max(cgImage.width, cgImage.height) == 200)
    }

    @Test
    func loadedImageIsServedFromMemory() async throws {
        // Given
        let url = try TestImages.file(width: 400, height: 400)
        let first = try #require(await ImageLoader.image(for: url, maxPixel: 100))
        try FileManager.default.removeItem(at: url)

        // When
        let second = await ImageLoader.image(for: url, maxPixel: 100)

        // Then
        #expect(second === first)
        #expect(ImageLoader.cachedImage(for: url, maxPixel: 100) === first)
    }

    @Test
    func invalidateDropsEverySize() async throws {
        // Given
        let url = try TestImages.file(width: 400, height: 400)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await ImageLoader.image(for: url)
        _ = await ImageLoader.image(for: url, maxPixel: 100)

        // When
        ImageLoader.invalidate(url)

        // Then
        #expect(ImageLoader.cachedImage(for: url) == nil)
        #expect(ImageLoader.cachedImage(for: url, maxPixel: 100) == nil)
    }

    @Test
    func fillingSizeKeepsTheShortSideSharp() async throws {
        // Given
        let url = try TestImages.file(width: 1000, height: 2000)
        defer { try? FileManager.default.removeItem(at: url) }

        // When
        let image = try #require(await ImageLoader.image(for: url, size: .filling(CGSize(width: 600, height: 400))))

        // Then
        let cgImage = try #require(image.cgImage)
        #expect(cgImage.width >= 600)
        #expect(cgImage.width < 1000)
    }

    @Test
    func smallImageIsNotEnlargedToFill() async throws {
        // Given
        let url = try TestImages.file(width: 200, height: 100)
        defer { try? FileManager.default.removeItem(at: url) }

        // When
        let image = try #require(await ImageLoader.image(for: url, size: .filling(CGSize(width: 900, height: 900))))

        // Then
        #expect(image.cgImage?.width == 200)
    }

    @Test
    func primedImageIsReturnedWithoutLoading() async {
        // Given
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        let image = TestImages.make(width: 10, height: 10)

        // When
        ImageLoader.prime(image, for: url)

        // Then
        #expect(await ImageLoader.image(for: url) === image)
    }

    @Test
    func webURLUsesTheRemoteLoader() async throws {
        // Given
        let url = try #require(URL(string: "https://imagekit.test/\(UUID().uuidString).jpg"))
        let image = TestImages.make(width: 10, height: 10)
        ImageLoader.remoteLoader = { _, _ in image }
        defer { ImageLoader.remoteLoader = nil }

        // When
        let loaded = await ImageLoader.image(for: url)

        // Then
        #expect(loaded === image)
    }

    @Test
    func webURLWithoutRemoteLoaderGivesNothing() async throws {
        // Given
        let url = try #require(URL(string: "https://imagekit.test/\(UUID().uuidString).jpg"))

        // When
        let loaded = await ImageLoader.image(for: url)

        // Then
        #expect(loaded == nil)
    }

    @Test
    func prefetchedImagesAreReadyInMemory() async throws {
        // Given
        let urls = try (0..<3).map { _ in try TestImages.file(width: 400, height: 300) }
        defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }

        // When
        ImageLoader.prefetch(urls, maxPixel: 100)
        let deadline = ContinuousClock.now + .seconds(5)
        while urls.contains(where: { ImageLoader.cachedImage(for: $0, maxPixel: 100) == nil }), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        // Then
        for url in urls {
            #expect(ImageLoader.cachedImage(for: url, maxPixel: 100) != nil)
        }
    }

    @Test
    func removeAllEmptiesTheMemoryCache() async throws {
        // Given
        let url = try TestImages.file(width: 100, height: 100)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await ImageLoader.image(for: url)

        // When
        ImageLoader.removeAll()

        // Then
        #expect(ImageLoader.cachedImage(for: url) == nil)
    }

    @Test
    func anySizeOfALoadedPhotoIsAvailable() async throws {
        // Given
        let url = try TestImages.file(width: 400, height: 300)
        defer { try? FileManager.default.removeItem(at: url) }
        let loaded = try #require(await ImageLoader.image(for: url, maxPixel: 100))

        // When
        let any = ImageLoader.anyCachedImage(for: url)

        // Then
        #expect(any === loaded)
    }

    @Test
    func largerPhotoInMemoryServesSmallerSizes() async throws {
        // Given
        let url = try TestImages.file(width: 800, height: 600)
        defer { try? FileManager.default.removeItem(at: url) }
        let prefetched = try #require(await ImageLoader.image(for: url, maxPixel: 600))

        // When
        let smaller = ImageLoader.cachedImage(for: url, maxPixel: 300)
        let filling = ImageLoader.cachedImage(for: url, size: .filling(CGSize(width: 400, height: 300)))

        // Then
        #expect(smaller === prefetched)
        #expect(filling === prefetched)
    }

    @Test
    func smallerPhotoInMemoryDoesNotServeLargerSizes() async throws {
        // Given
        let url = try TestImages.file(width: 800, height: 600)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await ImageLoader.image(for: url, maxPixel: 100)

        // When
        let larger = ImageLoader.cachedImage(for: url, maxPixel: 400)

        // Then
        #expect(larger == nil)
    }
}
