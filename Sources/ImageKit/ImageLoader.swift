#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import ImageIO

// MARK: - ImageLoader
public typealias RemoteImageLoader = @Sendable (URL, CGFloat?) async -> PlatformImage?

@MainActor
public enum ImageLoader {
    public static var remoteLoader: RemoteImageLoader?

    public static var memoryLimit: Int {
        get { cache.totalCostLimit }
        set { cache.totalCostLimit = newValue }
    }

    private static let cache: NSCache<NSString, PlatformImage> = {
        let c = NSCache<NSString, PlatformImage>()
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    private static var inFlight: [NSString: Task<PlatformImage?, Never>] = [:]

    public static func image(for url: URL?, maxPixel: CGFloat? = nil) async -> PlatformImage? {
        guard let url else { return nil }
        let key = key(url, maxPixel)
        if let cached = cachedImage(for: url, maxPixel: maxPixel) { return cached }

        let task = inFlight[key] ?? {
            let remote = remoteLoader
            let created = Task { await loadAndDecode(url: url, maxPixel: maxPixel, remote: remote) }
            inFlight[key] = created
            return created
        }()

        let image = await task.value

        if inFlight[key] == task {
            inFlight[key] = nil
            if let image { cache.setObject(image, forKey: key, cost: image.bitmapCost) }
        }
        return image
    }

    public static func cachedImage(for url: URL, maxPixel: CGFloat? = nil) -> PlatformImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    public static func prime(_ image: PlatformImage, for url: URL?, maxPixel: CGFloat? = nil) {
        guard let url else { return }
        let key = key(url, maxPixel)
        inFlight.removeValue(forKey: key)?.cancel()
        cache.setObject(image, forKey: key, cost: image.bitmapCost)
    }

    public static func prefetch(_ urls: [URL], maxPixel: CGFloat? = nil) {
        for url in urls where cachedImage(for: url, maxPixel: maxPixel) == nil {
            Task(priority: .utility) { _ = await image(for: url, maxPixel: maxPixel) }
        }
    }

    public static func removeAll() {
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        cache.removeAllObjects()
    }

    public static func invalidate(_ url: URL?, maxPixel: CGFloat? = nil) {
        guard let url else { return }
        let key = key(url, maxPixel)
        inFlight.removeValue(forKey: key)?.cancel()
        cache.removeObject(forKey: key)
    }

    private static func key(_ url: URL, _ maxPixel: CGFloat?) -> NSString {
        "\(url.absoluteString)#\(maxPixel.map { Int($0) } ?? 0)" as NSString
    }

    // MARK: - Off-main work
    @concurrent
    nonisolated private static func loadAndDecode(url: URL, maxPixel: CGFloat?, remote: RemoteImageLoader?) async -> PlatformImage? {
        guard !Task.isCancelled else { return nil }
        guard url.isFileURL else { return await remote?(url, maxPixel) }
        guard let data = try? Data(contentsOf: url), !Task.isCancelled else { return nil }
        return decode(data, maxPixel: maxPixel)
    }

    nonisolated private static func decode(_ data: Data, maxPixel: CGFloat?) -> PlatformImage? {
        guard let maxPixel else { return PlatformImage(data: data) }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return PlatformImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return PlatformImage(data: data)
        }
        return PlatformImage(cgImage: cgImage)
    }
}

// MARK: - Bitmap cost
private extension PlatformImage {
    var bitmapCost: Int {
        guard let cg = cgImage else { return 1 }
        return cg.bytesPerRow * cg.height
    }
}
