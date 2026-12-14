#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import ImageIO

// MARK: - ImageLoader
/// Loads a photo from a web URL, at most the given longest side in pixels.
public typealias RemoteImageLoader = @Sendable (URL, CGFloat?) async -> PlatformImage?

/// Decodes photos and keeps them in memory. ``CachedImage`` and ``AvatarView`` use it.
///
/// A photo is decoded on a background thread and shrunk to the requested size.
/// If several views ask for the same photo at once, it's decoded once.
@MainActor
public enum ImageLoader {
    /// Loads photos at web URLs. Without it, web URLs give no image.
    ///
    /// Plug in the library you use for web images, for example Kingfisher.
    public static var remoteLoader: RemoteImageLoader?

    /// How much memory decoded photos may take, in bytes.
    ///
    /// The default is an eighth of the device's memory, at most 512 MB. The system also frees the cache when memory runs low.
    public static var memoryLimit: Int {
        get { cache.totalCostLimit }
        set { cache.totalCostLimit = newValue }
    }

    private static let cache: NSCache<NSString, PlatformImage> = {
        let c = NSCache<NSString, PlatformImage>()
        c.totalCostLimit = Int(min(ProcessInfo.processInfo.physicalMemory / 8, 512 * 1024 * 1024))
        return c
    }()

    private static var inFlight: [NSString: Task<PlatformImage?, Never>] = [:]
    private static var keysByURL: [URL: Set<NSString>] = [:]

    /// Returns the photo at the URL, from memory or decoded.
    ///
    /// - Parameters:
    ///   - url: A file or web URL.
    ///   - maxPixel: The longest side to decode the photo at, in pixels. `nil` keeps its full size.
    /// - Returns: The photo, or `nil` when it can't be loaded.
    public static func image(for url: URL?, maxPixel: CGFloat? = nil) async -> PlatformImage? {
        guard let url else { return nil }
        return await image(for: url, size: .maxPixel(maxPixel))
    }

    /// Returns the photo if it's already in memory at this size.
    public static func cachedImage(for url: URL, maxPixel: CGFloat? = nil) -> PlatformImage? {
        cachedImage(for: url, size: .maxPixel(maxPixel))
    }

    /// Starts loading photos before they appear, so they show at once.
    ///
    /// Pass the largest size the photos show at. Any view that shows them at that size
    /// or smaller finds them in memory.
    ///
    /// - Parameters:
    ///   - urls: The photos to load.
    ///   - maxPixel: The longest side to decode them at, in pixels.
    public static func prefetch(_ urls: [URL], maxPixel: CGFloat) {
        for url in urls where cachedImage(for: url, maxPixel: maxPixel) == nil {
            Task(priority: .utility) { _ = await image(for: url, maxPixel: maxPixel) }
        }
    }

    /// Puts a photo you already have into memory for the URL, such as one just saved.
    public static func prime(_ image: PlatformImage, for url: URL?, maxPixel: CGFloat? = nil) {
        guard let url else { return }
        let key = key(url, .maxPixel(maxPixel))
        inFlight.removeValue(forKey: key)?.cancel()
        store(image, for: url, key: key)
    }

    /// Forgets every size of the photo at the URL, so it's decoded again next time.
    public static func invalidate(_ url: URL?) {
        guard let url, let keys = keysByURL.removeValue(forKey: url) else { return }
        for key in keys {
            inFlight.removeValue(forKey: key)?.cancel()
            cache.removeObject(forKey: key)
        }
    }

    /// Forgets every photo in memory and stops the loads in progress.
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
        if let cached = cachedImage(for: url, size: size) { return cached }
        let key = key(url, size)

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
        if let image = cache.object(forKey: key) { return image }
        forget(key, of: url)
        for other in keysByURL[url] ?? [] {
            guard let image = cache.object(forKey: other) else {
                forget(other, of: url)
                continue
            }
            if image.covers(size) { return image }
        }
        return nil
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

    @concurrent
    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat?) async -> PlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return decode(source, size: .maxPixel(maxPixel))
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

    func covers(_ size: ImageLoader.Size) -> Bool {
        guard let cg = cgImage else { return false }
        switch size {
        case .maxPixel(let maxPixel):
            guard let maxPixel else { return false }
            return CGFloat(max(cg.width, cg.height)) >= maxPixel
        case .filling(let target):
            return CGFloat(cg.width) >= target.width && CGFloat(cg.height) >= target.height
        }
    }
}
