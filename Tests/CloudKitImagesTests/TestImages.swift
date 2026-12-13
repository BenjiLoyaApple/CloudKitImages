import CoreGraphics
import Foundation
import ImageIO
@testable import CloudKitImages

enum TestImages {
    static func make(width: Int, height: Int, opaque: Bool = true) -> PlatformImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if opaque {
            for x in stride(from: 0, to: width, by: 8) {
                context.setFillColor(CGColor(red: CGFloat(x % 256) / 255, green: 0.4, blue: 0.7, alpha: 1))
                context.fill(CGRect(x: x, y: 0, width: 8, height: height))
            }
        } else {
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
        return PlatformImage(cgImage: context.makeImage()!)
    }

    static func file(width: Int, height: Int) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        let preset = ImageCompressionPreset(maxDimension: CGFloat(max(width, height)), targetKB: 10_000)
        try ImageCompressor.data(from: make(width: width, height: height), preset: preset).write(to: url)
        return url
    }

    static func pixel(atX x: Int, y: Int, of data: Data) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (pixel[0], pixel[1], pixel[2])
    }

    static func size(of data: Data) -> (width: Int, height: Int) {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        return (image.width, image.height)
    }
}
