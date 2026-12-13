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
    private static var keysByURL: [URL: Set<NSString>] = [:]

    public static func image(for url: URL?, maxPixel: CGFloat? = nil) async -> PlatformImage? {
        guard let url else { return nil }
        return await image(for: url, size: .maxPixel(maxPixel))
    }

    public static func cachedImage(for url: URL, maxPixel: CGFloat? = nil) -> PlatformImage? {
        cachedImage(for: url, size: .maxPixel(maxPixel))
    }

    public static func prefetch(_ urls: [URL], maxPixel: CGFloat? = nil) {
        for url in urls where cachedImage(for: url, maxPixel: maxPixel) == nil {
            Task(priority: .utility) { _ = await image(for: url, maxPixel: maxPixel) }
        }
    }

    public static func prime(_ image: PlatformImage, for url: URL?, maxPixel: CGFloat? = nil) {
        guard let url else { return }
        let key = key(url, .maxPixel(maxPixel))
        inFlight.removeValue(forKey: key)?.cancel()
        store(image, for: url, key: key)
    }

    public static func invalidate(_ url: URL?) {
        guard let url, let keys = keysByURL.removeValue(forKey: url) else { return }
        for key in keys {
            inFlight.removeValue(forKey: key)?.cancel()
            cache.removeObject(forKey: key)
        }
    }

    public static func removeAll() {
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        keysByURL.removeAll()
        cache.removeAllObjects()
    }

    // MARK: - Sizes
    enum Size: Equatable {
        case maxPixel(CGFloat?)
        case filling(CGSize)
    }

    static func image(for url: URL, size: Size) async -> PlatformImage? {
        let key = key(url, size)
        if let cached = cache.object(forKey: key) { return cached }

        let task = inFlight[key] ?? {
            let remote = remoteLoader
            let created = Task { await loadAndDecode(url: url, size: size, remote: remote) }
            inFlight[key] = created
            return created
        }()

        let image = await task.value

        if inFlight[key] == task {
            inFlight[key] = nil
            if let image { store(image, for: url, key: key) }
        }
        return image
    }

    static func cachedImage(for url: URL, size: Size) -> PlatformImage? {
        cache.object(forKey: key(url, size))
    }

    static func anyCachedImage(for url: URL) -> PlatformImage? {
        keysByURL[url]?.lazy.compactMap { cache.object(forKey: $0) }.first
    }

    private static func store(_ image: PlatformImage, for url: URL, key: NSString) {
        cache.setObject(image, forKey: key, cost: image.bitmapCost)
        keysByURL[url, default: []].insert(key)
    }

    private static func key(_ url: URL, _ size: Size) -> NSString {
        switch size {
        case .maxPixel(let maxPixel):
            "\(url.absoluteString)#\(maxPixel.map { Int($0) } ?? 0)" as NSString
        case .filling(let target):
            "\(url.absoluteString)#\(Int(target.width))x\(Int(target.height))" as NSString
        }
    }

    // MARK: - Off-main work
    @concurrent
    nonisolated private static func loadAndDecode(url: URL, size: Size, remote: RemoteImageLoader?) async -> PlatformImage? {
        guard !Task.isCancelled else { return nil }
        guard url.isFileURL else {
            switch size {
            case .maxPixel(let maxPixel): return await remote?(url, maxPixel)
            case .filling(let target): return await remote?(url, max(target.width, target.height))
            }
        }
        guard let data = try? Data(contentsOf: url), !Task.isCancelled else { return nil }
        return decode(data, size: size)
    }

    nonisolated static func decode(_ data: Data, size: Size) -> PlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return PlatformImage(data: data)
        }
        let maxPixel: CGFloat?
        switch size {
        case .maxPixel(let value): maxPixel = value
        case .filling(let target): maxPixel = fillingMaxPixel(of: source, target: target)
        }
        guard let maxPixel else { return PlatformImage(data: data) }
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

    nonisolated private static func fillingMaxPixel(of source: CGImageSource, target: CGSize) -> CGFloat? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              var height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0
        else { return max(target.width, target.height) }
        if let orientation = properties[kCGImagePropertyOrientation] as? UInt32, orientation >= 5 {
            swap(&width, &height)
        }
        let scale = max(target.width / width, target.height / height)
        guard scale < 1 else { return nil }
        return (max(width, height) * scale).rounded(.up)
    }
}

// MARK: - Bitmap cost
private extension PlatformImage {
    var bitmapCost: Int {
        guard let cg = cgImage else { return 1 }
        return cg.bytesPerRow * cg.height
    }
}
