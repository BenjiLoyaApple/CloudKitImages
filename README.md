# ImageKit

Photos for SwiftUI apps on CloudKit. Libraries like Kingfisher do this for photos at web addresses: show them with one line, cache them, keep scrolling smooth. ImageKit does the same for photos stored in CloudKit — plus avatars with initials, and picking and compressing photos before you save them. iOS 26 and macOS 26, no dependencies.

![Avatars](Assets/avatars.png)

## Quick start

```swift
import ImageKit

// 1. When you read the record, keep the photo as a file that stays between launches
let car = Car(
    name: record["name"] as? String ?? "",
    imageURL: CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: "CarPhotos")
)

// 2. Show it
CachedImage(url: car.imageURL, maxPixel: 900)
    .scaledToFill()
    .frame(height: 220)
    .clipped()
```

That's all. The photo is read from disk in the background, shrunk to the size you need, and kept in memory — next time it shows at once, without a placeholder. After a relaunch it comes from disk, and CloudKit doesn't download it again.

## Why you need it

CloudKit stores a photo as a `CKAsset`. Showing it well takes more work than it seems:

- **`CKAsset.fileURL` is temporary.** CloudKit may delete the file, and the URL changes on every fetch. To any cache, the same photo looks new each time — so it's downloaded and decoded again and again.
- **CloudKit downloads assets with every fetch** unless you ask it not to — on every launch and every refresh.
- **Full-size photos are heavy.** A 4000×3000 photo takes 48 MB in memory when decoded, even if it's shown as a 40 pt avatar. A list of them stutters and runs out of memory.
- **`AsyncImage` doesn't help**: it works with web URLs only, and has no memory cache.
- **Photos people pick are huge.** A camera photo is 3–10 MB; saved as is, it costs CloudKit storage, and everyone downloads all of it.

| Problem | What ImageKit does |
| --- | --- |
| Temporary asset files | `CloudKitAssetCache` copies each asset to a file with a stable name that stays between launches |
| Repeated downloads | `CloudKitAssetCache.needsAsset` tells which records already have their photo on disk, so you fetch only the rest |
| Heavy decoding | `ImageLoader` decodes in the background and shrinks to `maxPixel` |
| Slow scrolling | a memory cache shows a photo it has seen at once; `prefetch` prepares photos before they appear |
| Avatars | `AvatarView` shows the photo in a circle or the person's initials, with an optional edit menu |
| Huge uploads | `ImagePickerViewModel` compresses a picked photo to the size and quality you set |

## What's inside

| Type | Use it to |
| --- | --- |
| `CloudKitAssetCache` | keep asset files on disk between launches, and skip downloading the ones you have |
| `CachedImage` | show a photo, with a placeholder while it loads |
| `AvatarView` | show a round avatar, or initials when there is no photo; let people pick or remove it |
| `ImagePickerViewModel` | let people pick, replace or remove a photo in an edit form, and get a compressed file to save |
| `ImageCompressionPreset` | say how small a saved photo must be: longest side in pixels and size in KB |
| `ImageLoader` | the engine behind the views: prefetch, cache control, loading outside a view |
| `PlatformImage` | `UIImage` on iOS, `NSImage` on macOS |

## How it works

ImageKit keeps photos in two layers:

1. **Disk** — `CloudKitAssetCache`. When you read a record, it copies the asset into the Caches folder under a name made from the record ID and its change tag. The same photo keeps the same URL across launches; when the record changes, the new photo gets a new file and the old one is deleted.
2. **Memory** — `ImageLoader`. `CachedImage` and `AvatarView` ask it for a URL. It decodes the file on a background thread, shrinks it to `maxPixel`, and keeps the result in memory. If several views ask for the same photo at once, it's decoded once.

When people add a photo, `ImagePickerViewModel` compresses it to a JPEG file. You save that file as a `CKAsset`, and the photo goes straight into the memory cache — lists show it at once.

## Installation

**Xcode:** File → Add Package Dependencies… → paste the URL below → add the `ImageKit` library to your app targets.

```
https://github.com/BenjiLoyaApple/ImageKit
```

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/BenjiLoyaApple/ImageKit", from: "0.3.0")
]
```

Then `import ImageKit` in the files that use it.

## 1. Keep asset files between launches

Use `CloudKitAssetCache.stableURL` instead of `CKAsset.fileURL` when you turn a record into your model:

```swift
let imageURL = CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: "CarPhotos")
```

- `subdirectory` is a folder in Caches, one per kind of photo: `"CarPhotos"`, `"Avatars"`.
- Each folder keeps up to 200 MB; the files used longest ago are deleted first.
- For other files, such as videos, pass `fileExtension: "mp4"`. The default is `"jpg"`.

**Skip downloading photos you already have.** Fetch lists without the asset field (`desiredKeys`), then fetch the asset only for records whose file isn't on disk yet:

```swift
let missing = records
    .filter { CloudKitAssetCache.needsAsset(for: $0, subdirectory: "CarPhotos") }
    .map(\.recordID)
let results = try await database.records(for: missing, desiredKeys: ["image"])
for case .success(let record) in results.values {
    CloudKitAssetCache.store(record, assetKey: "image", subdirectory: "CarPhotos")
}
```

`store` also remembers records that have no photo at all, so they aren't fetched again during this launch.

## 2. Show a photo

The short form gives you a resizable image and a light gray placeholder:

```swift
CachedImage(url: car.imageURL, maxPixel: 900)
    .scaledToFill()
    .frame(height: 220)
    .clipShape(.rect(cornerRadius: 16))
```

For your own look, pass two closures: the first gets the loaded `Image`, the second shows until it's ready, or when there is no photo:

```swift
CachedImage(url: car.imageURL, maxPixel: 900) { image in
    image
        .resizable()
        .scaledToFill()
} placeholder: {
    Image(systemName: "car.fill")
        .foregroundStyle(.tertiary)
}
```

`maxPixel` is the longest side of the decoded picture in pixels. Use about the view size × 3: a 300 pt wide card needs 900. Leave it out to decode the full size. In long lists it saves a lot of memory.

## 3. Prefetch

Prepare photos before they appear — for example, the next page of a list, or the cars on the first screen while the splash is showing:

```swift
ImageLoader.prefetch(cars.compactMap(\.imageURL), maxPixel: 900)
```

Use the same `maxPixel` as the view that will show them, so the view finds them in the cache.

## 4. Show an avatar

```swift
AvatarView(url: user.avatarURL, fullName: user.fullName, size: 44)
```

- With a photo, it shows the photo in a circle, decoded at exactly the size on screen.
- Without one, it shows up to two initials on a gray circle: "Benji Loya" → **BL**, "Maria" → **M**.

**Editable avatar.** With `isEditable: true` it gets a button: **+** opens the photo picker; when there is a photo, a menu offers **Choose Another Photo** and **Remove Photo**:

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

## 5. Let people pick, change or remove a photo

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
        CachedImage(url: photo.originalURL)
            .scaledToFill()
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

**A photo from somewhere else** — the file importer, a drop, the camera, a video frame — goes through the same `pick`, as a closure that returns the image:

```swift
photo.pick {
    guard let image = PlatformImage(data: try Data(contentsOf: url)) else { throw ImagePickError.decodeFailed }
    return image
}
```

What `pick` does:

- Loads and compresses in the background: shrinks the photo until its longest side fits `maxDimension`, then lowers JPEG quality until the file fits `targetKB`. Small photos are never enlarged.
- Fills transparent areas with white, since JPEG has no transparency — a PNG logo keeps a white background, not a black one.
- If the person picks again before the first photo is ready, only the newer one is kept.
- On failure, `error` gets a message ready to show.

| Property | What it tells |
| --- | --- |
| `displayImage` | the photo to show: the picked one, or `nil` |
| `originalURL` | the saved photo the form started with |
| `hasPickedImage` | a new photo was picked |
| `isRemoved` | the person removed the photo |
| `hasChanges` | something changed, so there is something to save |
| `pickGeneration` | changes on every pick, remove and save — use it to tie your own data (such as a video) to the current pick |

`clearPickedSelection()` drops the picked photo and goes back to the original; `setRemoved(false)` undoes a removal.

## 6. Save

```swift
func save() async throws {
    await photo.finishPicking()                    // wait if compression is still running

    let fileURL = try photo.resolveFinalURL()      // new JPEG file, the original URL, or nil if removed
    record["image"] = fileURL.map { CKAsset(fileURL: $0) }
    let saved = try await database.save(record)

    if photo.hasPickedImage, let fileURL {
        try? FileManager.default.removeItem(at: fileURL)    // the new JPEG was a temporary file
    }
    let savedURL = CloudKitAssetCache.stableURL(for: saved, assetKey: "image", subdirectory: "CarPhotos")
    photo.markSaved(finalURL: savedURL)
}
```

| Before `save` | What happens |
| --- | --- |
| new photo picked | `resolveFinalURL()` writes it to a temporary JPEG; `markSaved` puts it in the memory cache under the saved URL, so lists show it at once |
| photo removed | `resolveFinalURL()` returns `nil`; `remove()` has already dropped the old photo from the cache |
| nothing changed | `resolveFinalURL()` returns the original URL; `hasChanges` is `false`, so you can skip saving |

## Cache control

```swift
ImageLoader.memoryLimit = 150_000_000                          // memory cache size in bytes, 80 MB by default
ImageLoader.prime(image, for: url)                              // put an image you already have into the cache
ImageLoader.invalidate(url)                                     // drop one photo, for example after deleting the record
ImageLoader.removeAll()                                         // empty the memory cache
CloudKitAssetCache.removeAll(in: "Avatars")                     // delete a folder of files, for example on sign-out
let image = await ImageLoader.image(for: url, maxPixel: 300)    // load outside a view
```

The system also empties the memory cache when the device runs low on memory, and may clear the Caches folder when it runs low on space. Photos are then read or downloaded again.

## Photos at web addresses

ImageKit is built for CloudKit, where every photo is a local file. If some photos in your app come from web addresses, plug in a downloader once at launch — `URLSession`, or a web image library such as Kingfisher. `CachedImage` and `AvatarView` then show both kinds:

```swift
ImageLoader.remoteLoader = { url, maxPixel in
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return PlatformImage(data: data)
}
```

Without a remote loader, web URLs show the placeholder.

## Localization

Texts are looked up in your app's `Localizable.xcstrings`. Add these keys to translate them:

- `Choose Another Photo`
- `Remove Photo`
- `Failed to load the selected image.`
- `Failed to encode image.`

## License

MIT. See [LICENSE](LICENSE).
