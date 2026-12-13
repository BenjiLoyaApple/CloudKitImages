import SwiftUI
import PhotosUI
import ImageIO

// MARK: - ImagePickerViewModel
@Observable
@MainActor
public final class ImagePickerViewModel {

    public var displayImage: PlatformImage?
    public var error: String?

    public private(set) var originalURL: URL?
    public private(set) var isRemoved = false
    private var pickedImageData: Data?
    public private(set) var pickGeneration = 0
    @ObservationIgnored private var pickTask: Task<Void, Never>?

    private let preset: ImageCompressionPreset

    public init(
        preset: ImageCompressionPreset,
        originalURL: URL? = nil,
        displayImage: PlatformImage? = nil
    ) {
        self.preset = preset
        self.originalURL = originalURL
        self.displayImage = displayImage
    }

    // MARK: - State
    public var pickedImage: PlatformImage? { pickedImageData == nil ? nil : displayImage }
    public var hasPickedImage: Bool { pickedImageData != nil }
    public var hasChanges: Bool { isRemoved || pickedImageData != nil }

    // MARK: - Pick
    public func pick(_ item: PhotosPickerItem) {
        let maxPixel = preset.maxDimension
        pick { try await item.loadImage(maxPixel: maxPixel) }
    }

    public func pick(_ load: @escaping () async throws -> PlatformImage) {
        let token = beginPick()
        cancelPickTask()
        pickTask = Task(priority: .userInitiated) {
            do {
                let image = try await load()
                await setPickedImage(image, token: token)
            } catch is CancellationError {
            } catch {
                guard token == pickGeneration else { return }
                self.error = (error as? LocalizedError)?.errorDescription
                    ?? String(localized: "Failed to load the selected image.", bundle: .module)
            }
        }
    }

    public func finishPicking() async {
        await pickTask?.value
    }

    private func cancelPickTask() {
        pickTask?.cancel()
        pickTask = nil
    }

    private func beginPick() -> Int {
        pickGeneration += 1
        error = nil
        return pickGeneration
    }

    private func setPickedImage(_ image: PlatformImage, token: Int) async {
        guard !Task.isCancelled, token == pickGeneration else { return }
        let preset = self.preset
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try ImageCompressor.data(from: image, preset: preset)
            }.value
            guard token == pickGeneration else { return }
            pickedImageData = data
            displayImage = PlatformImage(data: data) ?? image
            isRemoved = false
        } catch {
            guard token == pickGeneration else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Remove
    public func setRemoved(_ removed: Bool) {
        pickGeneration += 1
        cancelPickTask()
        isRemoved = removed
        error = nil
        if removed {
            ImageLoader.invalidate(originalURL)
            displayImage = nil
            pickedImageData = nil
        }
    }

    public func remove() { setRemoved(true) }

    // MARK: - Save
    public func save(_ upload: (URL?) async throws -> URL?) async throws {
        await finishPicking()
        let file = try resolveFinalURL()
        let isTemporary = pickedImageData != nil
        defer {
            if isTemporary, let file {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let saved = try await upload(file)
        markSaved(finalURL: saved)
    }

    public func resolveFinalURL() throws -> URL? {
        if isRemoved { return nil }
        if let data = pickedImageData {
            let url = URL.temporaryDirectory
                .appending(path: UUID().uuidString)
                .appendingPathExtension(preset.format.fileExtension)
            try data.write(to: url)
            return url
        }
        return originalURL
    }

    public func markSaved(finalURL: URL?) {
        pickGeneration += 1
        cancelPickTask()
        if let image = displayImage, let url = finalURL {
            ImageLoader.prime(image, for: url)
        }
        originalURL = finalURL
        isRemoved = false
        pickedImageData = nil
    }

    public func clearPickedSelection() {
        pickGeneration += 1
        cancelPickTask()
        pickedImageData = nil
        displayImage = nil
        isRemoved = false
        error = nil
    }
}

// MARK: - PhotosPickerItem decode
extension PhotosPickerItem {
    public func loadImage(maxPixel: CGFloat? = nil) async throws -> PlatformImage {
        guard let data = try await loadTransferable(type: Data.self),
              let image = await ImagePickerViewModel.downsample(data, maxPixel: maxPixel) else {
            throw ImagePickError.decodeFailed
        }
        return image
    }
}

extension ImagePickerViewModel {
    @concurrent
    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat?) async -> PlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return ImageLoader.decode(source, size: .maxPixel(maxPixel))
    }
}

// MARK: - ImagePickError
public enum ImagePickError: LocalizedError {
    case decodeFailed

    public var errorDescription: String? {
        String(localized: "Failed to load the selected image.", bundle: .module)
    }
}
