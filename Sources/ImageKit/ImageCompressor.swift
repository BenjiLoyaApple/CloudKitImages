#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - ImageCompressionPreset
public struct ImageCompressionPreset: Sendable {
    public let maxDimension: CGFloat
    public let targetKB: Int

    public init(maxDimension: CGFloat, targetKB: Int) {
        self.maxDimension = maxDimension
        self.targetKB = targetKB
    }
}

// MARK: - ImageCompressor
public nonisolated enum ImageCompressor {
    // MARK: Failure
    public enum Failure: LocalizedError {
        case encodingFailed

        public var errorDescription: String? {
            switch self {
            case .encodingFailed:
                return String(localized: "Failed to encode image.")
            }
        }
    }

    private static let minDimension: CGFloat = 200

    // MARK: jpegData
    public static func jpegData(from image: PlatformImage, preset: ImageCompressionPreset) throws -> Data {
        let targetBytes = preset.targetKB * 1024
        var dimension = preset.maxDimension

        while true {
            let resized = resize(image, maxDimension: dimension)
            if let data = bestJPEG(for: resized, targetBytes: targetBytes) {
                return data
            }
            let next = (dimension * 0.8).rounded()
            if next < minDimension {
                let smallest = resize(image, maxDimension: minDimension)
                guard let fallback = bestJPEG(for: smallest, targetBytes: targetBytes) else {
                    throw Failure.encodingFailed
                }
                return fallback
            }
            dimension = next
        }
    }

    // MARK: bestJPEG
    private static func bestJPEG(for image: PlatformImage, targetBytes: Int) -> Data? {
        var lo: CGFloat = 0.0
        var hi: CGFloat = 1.0
        var best: Data?

        for _ in 0 ..< 8 {
            let mid = (lo + hi) / 2
            guard let data = image.jpegData(compressionQuality: mid) else { continue }
            if data.count <= targetBytes {
                lo = mid
                best = data
            } else {
                hi = mid
            }
        }
        return best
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
