# ImageKit

Image loading, caching and compression for SwiftUI apps on iOS 26 and macOS 26, built for photos stored as CloudKit assets. No dependencies.

- **`CachedImage`** — shows a photo from a URL with a placeholder, downsampled to the size you need and cached in memory.
- **`AvatarView`** — a round avatar that falls back to the person's initials, with optional add and remove buttons.
- **`ImageLoader`** — the engine behind them: decodes local files (a `CKAsset` is a local file) off the main thread with ImageIO, keeps an 80 MB memory cache and never loads the same image twice at once.
- **`ImageCompressor`** — shrinks a photo to a maximum size and a JPEG size limit before you save it.
- **`ImagePickerViewModel`** — picks a photo from the library, compresses it and gives you a file URL to save; also handles removing a photo.

## Requirements

- iOS 26 / macOS 26
- Swift 6.2, Xcode 26

## Installation

**Xcode:** File → Add Package Dependencies… → paste the URL below → add the `ImageKit` library to your app targets.

```
https://github.com/BenjiLoyaApple/ImageKit
```

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/BenjiLoyaApple/ImageKit", from: "0.1.0")
]
```

## Showing photos

```swift
import ImageKit

CachedImage(url: car.imageAsset?.fileURL, maxPixel: 800) { image in
    image
        .resizable()
        .scaledToFill()
} placeholder: {
    Rectangle()
        .fill(.quaternary)
}
```

`maxPixel` is the longest side of the decoded bitmap. Pick roughly the view size times the screen scale: a 200 pt thumbnail on a 3× screen needs 600.

## Avatars

![Avatars](Assets/avatars.png)

```swift
AvatarView(url: profile.avatarURL, fullName: profile.fullName, size: 72)

AvatarView(
    image: viewModel.avatar.displayImage,
    fullName: viewModel.fullName,
    size: 120,
    isEditable: true,
    onPick: { viewModel.avatar.pick($0) },
    onRemove: { viewModel.avatar.remove() }
)
```

Without a photo the avatar shows up to two initials, for example "BL" for "Benji Loya".

## Picking and saving a photo

```swift
let photo = ImagePickerViewModel(preset: ImageCompressionPreset(maxDimension: 1200, targetKB: 100), originalURL: car.imageURL)

photo.pick(item)                              // from PhotosPicker
let fileURL = try photo.resolveFinalURL()     // compressed JPEG to save, the original URL, or nil when removed
record["image"] = fileURL.map(CKAsset.init(fileURL:))
photo.markSaved(finalURL: savedURL)           // puts the new photo in the cache, so it shows at once
```

Keep your presets in one place:

```swift
extension ImageCompressionPreset {
    static let avatar = ImageCompressionPreset(maxDimension: 300, targetKB: 50)
    static let hero = ImageCompressionPreset(maxDimension: 1200, targetKB: 100)
}
```

## Remote URLs

ImageKit reads local files itself. If some of your images are web URLs, plug in any downloader once at launch; everything above then works for both:

```swift
ImageLoader.remoteLoader = { url, maxPixel in
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return PlatformImage(data: data)
}
```

Without a remote loader web URLs show the placeholder.

## License

ImageKit is available under the MIT license. See [LICENSE](LICENSE).
