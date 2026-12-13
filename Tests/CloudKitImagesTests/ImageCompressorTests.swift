import Foundation
import ImageIO
import Testing
@testable import CloudKitImages

struct ImageCompressorTests {
    @Test
    func resultFitsTheSizeAndDimension() throws {
        // Given
        let image = TestImages.make(width: 3000, height: 2000)
        let preset = ImageCompressionPreset(maxDimension: 1200, targetKB: 100)

        // When
        let data = try ImageCompressor.data(from: image, preset: preset)

        // Then
        let size = TestImages.size(of: data)
        #expect(data.count <= 100 * 1024)
        #expect(max(size.width, size.height) <= 1200)
        #expect(size.width * 2 == size.height * 3)
    }

    @Test
    func smallImageIsNotEnlarged() throws {
        // Given
        let image = TestImages.make(width: 300, height: 200)
        let preset = ImageCompressionPreset(maxDimension: 1200, targetKB: 100)

        // When
        let data = try ImageCompressor.data(from: image, preset: preset)

        // Then
        let size = TestImages.size(of: data)
        #expect(size.width == 300)
        #expect(size.height == 200)
    }

    @Test
    func heicPresetMakesHEICData() throws {
        // Given
        let image = TestImages.make(width: 1200, height: 800)
        let preset = ImageCompressionPreset(maxDimension: 1200, targetKB: 100, format: .heic)

        // When
        let data = try ImageCompressor.data(from: image, preset: preset)

        // Then
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.heic")
        #expect(data.count <= 100 * 1024)
    }

    @Test
    func transparentAreasBecomeWhite() throws {
        // Given
        let image = TestImages.make(width: 400, height: 400, opaque: false)
        let preset = ImageCompressionPreset(maxDimension: 400, targetKB: 200)

        // When
        let data = try ImageCompressor.data(from: image, preset: preset)

        // Then
        let corner = TestImages.pixel(atX: 5, y: 5, of: data)
        let center = TestImages.pixel(atX: 200, y: 200, of: data)
        #expect(corner.red > 240 && corner.green > 240 && corner.blue > 240)
        #expect(center.red > 200 && center.green < 60 && center.blue < 60)
    }
}
