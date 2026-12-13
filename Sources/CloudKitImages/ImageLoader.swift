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
    enum Size: Equatable, Sendable {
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
        let key = key(url, size)
        guard let image = cache.object(forKey: key) else {
            forget(key, of: url)
            return nil
        }
        return image
    }

    static func anyCachedImage(for url: URL) -> PlatformImage? {
        for key in keysByURL[url] ?? [] {
            if let image = cache.object(forKey: key) { return image }
            forget(key, of: url)
        }
        return nil
    }

    private static func forget(_ key: NSString, of url: URL) {
        guard keysByURL[url]?.remove(key) != nil, keysByURL[url]?.isEmpty == true else { return }
        keysByURL[url] = nil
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
        return decodeFile(at: url, size: size)
    }

    nonisolated private static func decodeFile(at url: URL, size: Size) -> PlatformImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return decode(source, size: size)
    }

    nonisolated static func decode(_ source: CGImageSource, size: Size) -> PlatformImage? {
        guard let pixels = pixelSize(of: source) else { return nil }
        let longest = max(pixels.width, pixels.height)
        let maxPixel: CGFloat
        switch size {
        case .maxPixel(let value):
            maxPixel = min(value ?? longest, longest)
        case .filling(let target):
            maxPixel = min(longest * max(target.width / pixels.width, target.height / pixels.height), longest).rounded(.up)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(PlatformImage.init(cgImage:))
    }

    nonisolated private static func pixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0
        else { return nil }
        if let orientation = properties[kCGImagePropertyOrientation] as? UInt32, orientation >= 5 {
            return CGSize(width: height, height: width)
        }
        return CGSize(width: width, height: height)
    }
}

// MARK: - Bitmap cost
private extension PlatformImage {
    var bitmapCost: Int {
        guard let cg = cgImage else { return 1 }
        return cg.bytesPerRow * cg.height
    }
}
