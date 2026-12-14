import Foundation
import Testing
@testable import CloudKitImages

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
        let hadChanges = viewModel.hasChanges
        var uploaded: Data?
        try await viewModel.save { file in
            uploaded = try file.map { try Data(contentsOf: $0) }
            return nil
        }

        // Then
        let data = try #require(uploaded)
        #expect(hadChanges)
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
    func saveUploadsTheFileAndCleansUp() async throws {
        // Given
        let viewModel = ImagePickerViewModel(preset: preset)
        let saved = URL.temporaryDirectory.appending(path: "saved.jpg")
        viewModel.pick { TestImages.make(width: 600, height: 400) }
        var uploaded: URL?

        // When
        try await viewModel.save { file in
            uploaded = file
            return saved
        }

        // Then
        let file = try #require(uploaded)
        #expect(file.pathExtension == "jpg")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(viewModel.originalURL == saved)
        #expect(!viewModel.hasChanges)
        #expect(ImageLoader.cachedImage(for: saved) != nil)
    }

    @Test
    func failedUploadStillCleansUp() async throws {
        // Given
        let viewModel = ImagePickerViewModel(preset: preset)
        viewModel.pick { TestImages.make(width: 600, height: 400) }
        var uploaded: URL?

        // When
        await #expect(throws: CancellationError.self) {
            try await viewModel.save { file in
                uploaded = file
                throw CancellationError()
            }
        }

        // Then
        let file = try #require(uploaded)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(viewModel.hasChanges)
    }

    @Test
    func heicPresetSavesAHEICFile() async throws {
        // Given
        let viewModel = ImagePickerViewModel(preset: ImageCompressionPreset(maxDimension: 300, targetKB: 50, format: .heic))
        viewModel.pick { TestImages.make(width: 600, height: 400) }
        var uploaded: URL?

        // When
        try await viewModel.save { file in
            uploaded = file
            return nil
        }

        // Then
        #expect(uploaded?.pathExtension == "heic")
    }

    @Test
    func removedPhotoSavesAsNothing() async throws {
        // Given
        let original = URL.temporaryDirectory.appending(path: "original.jpg")
        let viewModel = ImagePickerViewModel(preset: preset, originalURL: original)
        var uploaded: URL? = original

        // When
        viewModel.remove()
        let hadChanges = viewModel.hasChanges
        try await viewModel.save { file in
            uploaded = file
            return nil
        }

        // Then
        #expect(hadChanges)
        #expect(uploaded == nil)
        #expect(viewModel.originalURL == nil)
    }

    @Test
    func untouchedPhotoKeepsTheOriginal() async throws {
        // Given
        let original = URL.temporaryDirectory.appending(path: "original.jpg")
        let viewModel = ImagePickerViewModel(preset: preset, originalURL: original)
        var uploaded: URL?

        // When
        try await viewModel.save { file in
            uploaded = file
            return file
        }

        // Then
        #expect(!viewModel.hasChanges)
        #expect(uploaded == original)
    }

    @Test
    func discardChangesKeepsTheSavedPhoto() async {
        // Given
        let original = URL.temporaryDirectory.appending(path: "original.jpg")
        let viewModel = ImagePickerViewModel(preset: preset, originalURL: original)
        viewModel.pick { TestImages.make(width: 600, height: 400) }
        await viewModel.finishPicking()
        viewModel.remove()

        // When
        viewModel.discardChanges()

        // Then
        #expect(!viewModel.hasChanges)
        #expect(!viewModel.isRemoved)
        #expect(viewModel.pickedImage == nil)
        #expect(viewModel.originalURL == original)
    }

    @Test
    func pickedPhotoIsDecodedAtThePresetSize() async throws {
        // Given
        let data = try ImageCompressor.data(
            from: TestImages.make(width: 4000, height: 3000),
            preset: ImageCompressionPreset(maxDimension: 4000, targetKB: 10_000)
        )

        // When
        let image = await ImagePickerViewModel.downsample(data, maxPixel: 300)

        // Then
        let cgImage = try #require(image?.cgImage)
        #expect(max(cgImage.width, cgImage.height) == 300)
    }
}
