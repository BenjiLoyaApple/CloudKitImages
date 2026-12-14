# Changelog

## 0.8.0

This release settles the API before 1.0.

- `CachedImage(url:) { phase in }` gives SwiftUI's own `AsyncImagePhase`, so a view can show a failure state. The content and placeholder form shows the placeholder on failure, as before.
- A photo in memory serves every smaller size. A photo prefetched for a full-width card shows at once in a thumbnail or an avatar, without decoding again.
- `ImageLoader.prefetch(_:maxPixel:)` needs `maxPixel`, so it never decodes full-size photos into memory by accident.
- One error type, `ImageError`, with `loadFailed` and `encodingFailed`.
- The edit button on `AvatarView` follows light and dark mode.

Breaking changes:

- `ImagePickError.decodeFailed` is now `ImageError.loadFailed`; `ImageCompressor.Failure.encodingFailed` is now `ImageError.encodingFailed`.
- `CachedImage` has one generic parameter, like `AsyncImage`. Code that names the type, such as `CachedImage<Image, Color>`, uses `CachedImage<_ConditionalContent<Image, Color>>` or `some View` instead.
- `ImageLoader.prefetch(_:)` without `maxPixel` is gone.

## 0.7.2

- The memory cache is sized by the device: an eighth of its memory, at most 512 MB, instead of a fixed 80 MB. Lists scroll back without decoding photos again.
- A photo folder over 200 MB is trimmed down to 140 MB, so the cleanup doesn't run again after every new photo.

## 0.7.1

- `AvatarView(photo:fullName:size:)` makes an editable avatar from the form's `ImagePickerViewModel` in one line.
- `AvatarView` loads photos through `CachedImage`, so avatars share its cache and size handling.
- `isEditable` is gone from `AvatarView`: pass `onPick` or `onRemove` to make it editable.
- `ImageCompressionPreset(maxDimension:)` is now `ImageCompressionPreset(maxPixel:)`, the same name the rest of the package uses.
- Faster compression: a photo that fits at full quality, or can't fit at all, is found after one or two encodes instead of eight.

## 0.7.0

A simpler `ImagePickerViewModel`: one way to do each thing — `pick`, `remove`, `discardChanges` and `save`.

Breaking changes:

- `clearPickedSelection()` and `setRemoved(false)` are now `discardChanges()`.
- `setRemoved(true)` is now `remove()`.
- `resolveFinalURL()`, `markSaved(finalURL:)` and `finishPicking()` are no longer public: `save(_:)` does all three. To save the photo with other fields, build the record inside its closure.
- `hasPickedImage` is gone: check `pickedImage != nil`.
- `displayImage` is read-only, and `init` no longer takes it.

## 0.6.3

- Documentation for the whole public API: Quick Help in Xcode and DocC.

## 0.6.2

- `CloudKitAssetCache.stableURL`: when the same record arrives twice at once, both calls now get the stable file. Before, one of them got CloudKit's temporary URL and left a stray copy on disk.

## 0.6.1

- A picked photo is decoded straight at the size of its preset. A 24-megapixel photo used to take about 100 MB of memory while it was being compressed; now it takes a few megabytes.
- `PhotosPickerItem.loadImage(maxPixel:)` decodes at the size you pass.

## 0.6.0

Renamed from **ImageKit** to **CloudKitImages**. Old GitHub links redirect; in code, replace `import ImageKit` with `import CloudKitImages`.

- `AvatarView` no longer flashes initials when its photo is already in memory.
- Photos are decoded straight from the file, reading only what the requested size needs.
- The memory cache forgets photos the system has already evicted.
- `pickedImage` no longer decodes the photo on every access.
- `CloudKitAssetCache.removeAll(in:)` clears only its own folder.
- The avatar's edit button shows only the actions you handle: no **+** without `onPick`.

## 0.5.0

- `CachedImage` shows any size of a photo already in memory while it measures itself — no placeholder flash when a cell scrolls back.
- `animation:` on `CachedImage` sets the fade-in; `nil` turns it off.
- The asset folder is checked for its size limit once, a couple of seconds after new files arrive, not after every file.
- Built-in English, Russian and Arabic translations for the avatar menu and error messages.

## 0.4.0

- `CachedImage` without `maxPixel` decodes the photo at the size it's shown at, covering the view when it fills.
- Photos read from disk fade in.
- `ImagePickerViewModel.save(_:)` saves in one call and cleans up the temporary file, even on failure.
- `ImageCompressionPreset(format: .heic)` saves HEIC.
- Avatar initials follow `.foregroundStyle` and `.backgroundStyle`.
- `ImageLoader.invalidate(_:)` drops a photo in every size.

## 0.3.0

- `CachedImage(url:)` in one line, with a default placeholder.
- `ImageLoader.prefetch(_:maxPixel:)`, `removeAll()` and `memoryLimit`; `CloudKitAssetCache.removeAll(in:)`.
- Avatar edit menu: **Choose Another Photo** and **Remove Photo**.
- `ImagePickerViewModel.pick { }` takes an image from any source.
- `AvatarView` decodes its photo at its size on screen.
- Transparent areas become white when compressed.
- Tests.

## 0.2.0

- `CloudKitAssetCache`: keeps `CKAsset` files on disk between launches and tells which records still need their asset downloaded.

## 0.1.0

- `CachedImage`, `AvatarView`, `ImagePickerViewModel`, `ImageCompressor` and `ImageLoader` with a memory cache.
