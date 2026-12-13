#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import ImageIO
import UniformTypeIdentifiers

// MARK: - ImageFormat
/// The file format of a compressed photo.
public enum ImageFormat: Sendable {
    /// JPEG: opens everywhere.
    case jpeg
    /// HEIC: about half the size of JPEG at the same quality.
    case heic

    /// The file extension: `jpg` or `heic`.
    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        }
    }

    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        }
    }
}

// MARK: - ImageCompressionPreset
/// How small a saved photo must be.
///
/// ```swift
/// let avatar = ImageCompressionPreset(maxDimension: 300, targetKB: 50)
/// ```
public struct ImageCompressionPreset: Sendable {
    /// The longest side, in pixels. Smaller photos aren't enlarged.
    public let maxDimension: CGFloat
    /// The largest file size, in kilobytes.
    public let targetKB: Int
    /// The file format.
    public let format: ImageFormat

    /// Creates a preset.
    ///
    /// - Parameters:
    ///   - maxDimension: The longest side, in pixels.
    ///   - targetKB: The largest file size, in kilobytes.
    ///   - format: The file format.
    public init(maxDimension: CGFloat, targetKB: Int, format: ImageFormat = .jpeg) {
        self.maxDimension = maxDimension
        self.targetKB = targetKB
        self.format = format
    }
}

// MARK: - ImageCompressor
/// Compresses a photo to fit a preset.
public nonisolated enum ImageCompressor {
    // MARK: Failure
    /// An error from ``ImageCompressor``.
    public enum Failure: LocalizedError {
        /// The photo couldn't be encoded.
        case encodingFailed

        public var errorDescription: String? {
            switch self {
            case .encodingFailed:
                return String(localized: "Failed to encode image.", bundle: .module)
            }
        }
    }

    private static let minDimension: CGFloat = 200

    // MARK: data
    /// Returns the photo as a file that fits the preset, at the best quality that fits.
    ///
    /// The photo is shrunk to the preset's longest side. If it still doesn't fit the size,
    /// it's made smaller step by step, down to 200 pixels. Transparent areas become white.
    ///
    /// - Throws: ``Failure/encodingFailed`` when the photo can't be encoded.
    public static func data(from image: PlatformImage, preset: ImageCompressionPreset) throws -> Data {
        let targetBytes = preset.targetKB * 1024
        var dimension = preset.maxDimension

        while true {
            let resized = resize(image, maxDimension: dimension)
            if let data = bestData(for: resized, format: preset.format, targetBytes: targetBytes) {
                return data
            }
            let next = (dimension * 0.8).rounded()
            if next < minDimension {
                let smallest = resize(image, maxDimension: minDimension)
                guard let fallback = bestData(for: smallest, format: preset.format, targetBytes: targetBytes) else {
                    throw Failure.encodingFailed
                }
                return fallback
            }
            dimension = next
        }
    }

    // MARK: bestData
    private static func bestData(for image: PlatformImage, format: ImageFormat, targetBytes: Int) -> Data? {
        guard let cgImage = image.cgImage else { return nil }
        var lo: CGFloat = 0.0
        var hi: CGFloat = 1.0
        var best: Data?

        for _ in 0 ..< 8 {
            let mid = (lo + hi) / 2
            guard let data = encode(cgImage, as: format, quality: mid) else { continue }
            if data.count <= targetBytes {
                lo = mid
                best = data
            } else {
                hi = mid
            }
        }
        return best
    }

    private static func encode(_ image: CGImage, as format: ImageFormat, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: resize
    #if canImport(UIKit)
    private static func resize(_ image: PlatformImage, maxDimension: CGFloat) -> PlatformImage {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let scale = min(1, maxDimension / max(pixelWidth, pixelHeight))
        let newSize = CGSize(width: (pixelWidth * scale).rounded(), height: (pixelHeight * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: newSize))
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
    #else
    private static func resize(_ image: PlatformImage, maxDimension: CGFloat) -> PlatformImage {
        guard let cgImage = image.cgImage else { return image }
        let scale = min(1, maxDimension / CGFloat(max(cgImage.width, cgImage.height)))
        let width = Int((CGFloat(cgImage.width) * scale).rounded())
        let height = Int((CGFloat(cgImage.height) * scale).rounded())
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return image }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage().map(PlatformImage.init(cgImage:)) ?? image
    }
    #endif
}
