import Foundation
import Testing
@testable import ImageKit

@MainActor
struct ImagePickerViewModelTests {
    private let preset = ImageCompressionPreset(maxDimension: 300, targetKB: 50)

    @Test
    func pickedImageIsCompressedAndReadyToSave() async throws {
        // Given
        let viewModel = ImagePickerViewModel(preset: preset)

        // When
        viewModel.pick { TestImages.make(width: 1200, height: 800) }
        await viewModel.finishPicking()
        let file = try #require(try viewModel.resolveFinalURL())
        defer { try? FileManager.default.removeItem(at: file) }

        // Then
        let data = try Data(contentsOf: file)
        #expect(viewModel.hasChanges)
        #expect(viewModel.displayImage != nil)
        #expect(data.count <= 50 * 1024)
        #expect(max(TestImages.size(of: data).width, TestImages.size(of: data).height) <= 300)
    }

    @Test
    func failedPickShowsAnError() async {
        // Given
        let viewModel = ImagePickerViewModel(preset: preset)

        // When
        viewModel.pick { throw ImagePickError.decodeFailed }
        await viewModel.finishPicking()

        // Then
        #expect(viewModel.error == ImagePickError.decodeFailed.errorDescription)
        #expect(!viewModel.hasChanges)
    }

    @Test
    func newerPickWins() async throws {
        // Given
        let viewModel = ImagePickerViewModel(preset: preset)

        // When
        viewModel.pick {
            try await Task.sleep(for: .seconds(1))
            return TestImages.make(width: 50, height: 50)
        }
        viewModel.pick { TestImages.make(width: 200, height: 100) }
        await viewModel.finishPicking()

        // Then
        let image = try #require(viewModel.pickedImage?.cgImage)
        #expect(image.width == 200)
    }

    @Test
    func removedPhotoSavesAsNothing() throws {
        // Given
        let original = URL.temporaryDirectory.appending(path: "original.jpg")
        let viewModel = ImagePickerViewModel(preset: preset, originalURL: original)

        // When
        viewModel.remove()

        // Then
        #expect(viewModel.isRemoved)
        #expect(viewModel.hasChanges)
        #expect(try viewModel.resolveFinalURL() == nil)
    }

    @Test
    func untouchedPhotoKeepsTheOriginal() throws {
        // Given
        let original = URL.temporaryDirectory.appending(path: "original.jpg")
        let viewModel = ImagePickerViewModel(preset: preset, originalURL: original)

        // When
        let url = try viewModel.resolveFinalURL()

        // Then
        #expect(!viewModel.hasChanges)
        #expect(url == original)
    }
}
