import SwiftUI
import PhotosUI
import ImageIO

// MARK: - ImagePickerViewModel
/// The state of a photo in an edit form: the saved one, a newly picked one, or none.
///
/// Four actions cover the whole form: ``pick(_:)-(PhotosPickerItem)``, ``remove()``,
/// ``discardChanges()`` and ``save(_:)``. A picked photo is compressed to the preset
/// right away and shown in ``displayImage``.
///
/// ```swift
/// let photo = ImagePickerViewModel(preset: .avatar, originalURL: user.avatarURL)
///
/// photo.pick(item)
///
/// try await photo.save { file in
///     try await uploadAvatar(file)
/// }
/// ```
@Observable
@MainActor
public final class ImagePickerViewModel {

    /// The photo to show: the picked one, or the one just saved.
    ///
    /// When it's `nil`, show ``originalURL``, unless ``isRemoved`` is `true`.
    public private(set) var displayImage: PlatformImage?
    /// A message to show when the last pick failed.
    public var error: String?

    /// The saved photo.
    public private(set) var originalURL: URL?
    /// Whether the person removed the photo.
    public private(set) var isRemoved = false
    private var pickedImageData: Data?
    /// Changes with every pick, removal, save and reset.
    ///
    /// Compare it to tell whether a result you made for a pick still belongs to the current one.
    public private(set) var pickGeneration = 0
    @ObservationIgnored private var pickTask: Task<Void, Never>?

    private let preset: ImageCompressionPreset

    /// Creates the state for a photo.
    ///
    /// - Parameters:
    ///   - preset: How small a picked photo must be.
    ///   - originalURL: The saved photo, if there is one.
    public init(preset: ImageCompressionPreset, originalURL: URL? = nil) {
        self.preset = preset
        self.originalURL = originalURL
    }

    // MARK: - State
    /// The picked photo, after compression. `nil` when nothing was picked.
    public var pickedImage: PlatformImage? { pickedImageData == nil ? nil : displayImage }
    /// Whether there's something to save: a new photo or a removal.
    public var hasChanges: Bool { isRemoved || pickedImageData != nil }

    // MARK: - Pick
    /// Loads and compresses a photo chosen in the photo picker.
    ///
    /// A newer pick replaces one still in progress.
    public func pick(_ item: PhotosPickerItem) {
        let maxPixel = preset.maxDimension
        pick { try await item.loadImage(maxPixel: maxPixel) }
    }

    /// Loads and compresses a photo from your own source, such as a file or a drop.
    ///
    /// A newer pick replaces one still in progress.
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

    func finishPicking() async {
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
    /// Marks the photo as removed. It also drops a picked photo.
    ///
    /// Call ``discardChanges()`` to keep the saved photo after all.
    public func remove() {
        pickGeneration += 1
        cancelPickTask()
        ImageLoader.invalidate(originalURL)
        isRemoved = true
        displayImage = nil
        pickedImageData = nil
        error = nil
    }

    /// Goes back to the saved photo: drops a picked photo, a removal and the error,
    /// and stops a pick in progress.
    public func discardChanges() {
        pickGeneration += 1
        cancelPickTask()
        pickedImageData = nil
        displayImage = nil
        isRemoved = false
        error = nil
    }

    // MARK: - Save
    /// Saves the photo in one call.
    ///
    /// Waits for a pick in progress, then calls `upload`. The temporary file is deleted afterwards,
    /// and the saved photo shows at once wherever its URL is used.
    ///
    /// - Parameter upload: Gets the compressed file to save, the original URL when nothing changed,
    ///   or `nil` when the photo was removed. Returns the URL the photo has from now on.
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

    private func resolveFinalURL() throws -> URL? {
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

    private func markSaved(finalURL: URL?) {
        pickGeneration += 1
        cancelPickTask()
        if let image = displayImage, let url = finalURL {
            ImageLoader.prime(image, for: url)
        }
        originalURL = finalURL
        isRemoved = false
        pickedImageData = nil
    }
}

// MARK: - PhotosPickerItem decode
extension PhotosPickerItem {
    /// Loads the chosen photo, decoded at most at the given longest side.
    ///
    /// The photo is decoded at that size straight from its data, upright,
    /// so a large camera photo never takes its full size in memory.
    ///
    /// - Parameter maxPixel: The longest side, in pixels. `nil` keeps the full size.
    /// - Throws: ``ImagePickError/decodeFailed`` when the photo can't be loaded.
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
/// An error from loading a picked photo.
public enum ImagePickError: LocalizedError {
    /// The photo couldn't be loaded or decoded.
    case decodeFailed

    public var errorDescription: String? {
        String(localized: "Failed to load the selected image.", bundle: .module)
    }
}
