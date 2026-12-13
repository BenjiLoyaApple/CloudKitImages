# ImageKit

Photos for SwiftUI apps that store images in CloudKit: show them with a cache, show avatars with initials, and let people pick a photo that is compressed before you save it. iOS 26 and macOS 26, no dependencies.

![Avatars](Assets/avatars.png)

## What's inside

| Type | Use it to |
| --- | --- |
| `CachedImage` | show a photo from a URL, with a placeholder while it loads |
| `AvatarView` | show a round avatar, or the person's initials when there is no photo |
| `ImagePickerViewModel` | let people pick, replace or remove a photo in an edit form, and get a compressed file to save |
| `ImageCompressionPreset` | say how small a saved photo must be: longest side in pixels and size in KB |
| `ImageLoader` | the engine behind `CachedImage` and `AvatarView`; you call it directly only to warm up or clear the cache |
| `PlatformImage` | `UIImage` on iOS, `NSImage` on macOS |

## How it works with CloudKit

A photo in CloudKit is a `CKAsset`. When you fetch a record, CloudKit downloads the asset to a file on the device and gives you its `fileURL`. ImageKit takes that file URL:

1. **Reading.** `CachedImage` and `AvatarView` pass the URL to `ImageLoader`. It decodes the file on a background thread, shrinks it to the size you asked for (`maxPixel`), and keeps the result in a memory cache (up to 150 images, 80 MB). The next time the same photo appears, it shows at once without a placeholder.
2. **Writing.** `ImagePickerViewModel` takes the photo the person picked, compresses it to your preset, and writes a JPEG file. You wrap that file in a `CKAsset` and save the record.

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

Then `import ImageKit` in the files that use it.

## 1. Show a photo

Keep the asset's file URL in your model when you read the record:

```swift
struct Car {
    let name: String
    let imageURL: URL?
}

let car = Car(
    name: record["name"] as? String ?? "",
    imageURL: (record["image"] as? CKAsset)?.fileURL
)
```

Show it with `CachedImage`. The first closure gets the loaded `Image`, the second is what shows until it's ready (or when there is no photo):

```swift
CachedImage(url: car.imageURL, maxPixel: 900) { image in
    image
        .resizable()
        .scaledToFill()
} placeholder: {
    Rectangle()
        .fill(.quaternary)
}
.frame(height: 220)
.clipShape(.rect(cornerRadius: 16))
```

`maxPixel` is the longest side of the decoded picture in pixels. Use about the view size × 3: a 300 pt wide card needs 900. Leave it out to decode the full size. Smaller values use much less memory in long lists.

## 2. Show an avatar

```swift
AvatarView(url: user.avatarURL, fullName: user.fullName, size: 44)
```

With a photo it shows the photo in a circle; without one, up to two initials on a gray circle: "Benji Loya" → **BL**, "Maria" → **M**.

## 3. Let people pick, change or remove a photo

Create one `ImagePickerViewModel` per photo in your form. Give it a compression preset and the current photo, if there is one:

```swift
extension ImageCompressionPreset {
    static let avatar = ImageCompressionPreset(maxDimension: 300, targetKB: 50)
    static let cover = ImageCompressionPreset(maxDimension: 1200, targetKB: 100)
}

@State private var photo = ImagePickerViewModel(preset: .cover, originalURL: car.imageURL)
@State private var pickerItem: PhotosPickerItem?
```

Show the current or newly picked photo and pass the person's choice to `pick`:

```swift
VStack {
    if let image = photo.displayImage {
        Image(platformImage: image)
            .resizable()
            .scaledToFill()
    } else {
        CachedImage(url: photo.originalURL) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.1) }
    }

    PhotosPicker("Choose Photo", selection: $pickerItem, matching: .images)

    if photo.originalURL != nil || photo.hasPickedImage {
        Button("Remove Photo", role: .destructive) { photo.remove() }
    }

    if let error = photo.error {
        Text(error)
            .foregroundStyle(.red)
    }
}
.onChange(of: pickerItem) { _, item in
    guard let item else { return }
    photo.pick(item)
    pickerItem = nil
}
```

For an avatar, `AvatarView` already has the add and remove buttons built in:

```swift
AvatarView(
    image: avatar.displayImage,
    fullName: user.fullName,
    size: 120,
    isEditable: true,
    onPick: { avatar.pick($0) },
    onRemove: { avatar.remove() }
)
```

`pick` loads and compresses the photo in the background: it shrinks it until the longest side fits `maxDimension` and lowers JPEG quality until the file fits `targetKB`.

## 4. Save

```swift
func save() async throws {
    await photo.finishPicking()                    // wait if compression is still running

    let fileURL = try photo.resolveFinalURL()      // new JPEG file, the original URL, or nil if removed
    record["image"] = fileURL.map { CKAsset(fileURL: $0) }
    let saved = try await database.save(record)

    if photo.hasPickedImage, let fileURL {
        try? FileManager.default.removeItem(at: fileURL)    // the new JPEG was a temporary file
    }
    photo.markSaved(finalURL: (saved["image"] as? CKAsset)?.fileURL)
}
```

| Before `save` | What happens |
| --- | --- |
| new photo picked | `resolveFinalURL()` writes it to a temporary JPEG; `markSaved` puts it in the cache under the saved URL, so lists show it at once |
| photo removed | `resolveFinalURL()` returns `nil`; `remove()` has already dropped the old photo from the cache |
| nothing changed | `resolveFinalURL()` returns the original URL; `hasChanges` is `false`, so you can skip saving |

## Cache control

You rarely need these, but they're there:

```swift
ImageLoader.prime(image, for: url)                              // put an image you already have into the cache
ImageLoader.invalidate(url)                                     // drop it, for example after deleting the record
let image = await ImageLoader.image(for: url, maxPixel: 300)    // load outside a view
```

## Web URLs

ImageKit reads local files, which is everything CloudKit gives you. If your app also has photos at web addresses (another backend, a CDN), connect a downloader once at launch; `CachedImage` and `AvatarView` then work with both kinds of URL:

```swift
ImageLoader.remoteLoader = { url, maxPixel in
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return PlatformImage(data: data)
}
```

Any library can sit behind it, for example Kingfisher. Without a remote loader, web URLs show the placeholder.

## License

ImageKit is available under the MIT license. See [LICENSE](LICENSE).
