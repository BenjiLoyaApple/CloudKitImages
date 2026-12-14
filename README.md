# CloudKitImages

[![Tests](https://github.com/BenjiLoyaApple/CloudKitImages/actions/workflows/tests.yml/badge.svg)](https://github.com/BenjiLoyaApple/CloudKitImages/actions/workflows/tests.yml)

Photos for SwiftUI apps on CloudKit. Libraries like Kingfisher do this for photos at web addresses: show them with one line, cache them, keep scrolling smooth. CloudKitImages does the same for photos stored in CloudKit — plus avatars with initials, and picking and compressing photos before you save them. iOS 26 and macOS 26, no dependencies.

<img src="Assets/photo-grid.png" width="600" alt="Any photos: trips, food, homes, pets, products, and a placeholder">

<img src="Assets/avatars.png" width="650" alt="Avatars: photo, initials, custom style, edit and add buttons">

> Renamed from **ImageKit** in 0.6.0. Old links redirect here; in your code, replace `import ImageKit` with `import CloudKitImages`.

## Quick start

```swift
import CloudKitImages

// 1. When you read the record, keep the photo as a file that stays between launches
let post = Post(
    title: record["title"] as? String ?? "",
    imageURL: CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: "PostPhotos")
)

// 2. Show it
CachedImage(url: post.imageURL)
    .scaledToFill()
    .frame(height: 220)
    .clipped()
```

That's all. The photo is read from disk in the background, shrunk to the size of the view on screen, fades in, and stays in memory — next time it shows at once, without a placeholder. After a relaunch it comes from disk, and CloudKit doesn't download it again.

## Why you need it

CloudKit stores a photo as a `CKAsset`. Showing it well takes more work than it seems:

- **`CKAsset.fileURL` is temporary.** CloudKit may delete the file, and the URL changes on every fetch. To any cache, the same photo looks new each time — so it's downloaded and decoded again and again.
- **CloudKit downloads assets with every fetch** unless you ask it not to — on every launch and every refresh.
- **Full-size photos are heavy.** A 4000×3000 photo takes 48 MB in memory when decoded, even if it's shown as a 40 pt avatar. A list of them stutters and runs out of memory.
- **`AsyncImage` doesn't help**: it works with web URLs only, and has no memory cache.
- **Photos people pick are huge.** A camera photo is 3–10 MB; saved as is, it costs CloudKit storage, and everyone downloads all of it.

| Problem | What CloudKitImages does |
| --- | --- |
| Temporary asset files | `CloudKitAssetCache` copies each asset to a file with a stable name that stays between launches |
| Repeated downloads | `CloudKitAssetCache.needsAsset` tells which records already have their photo on disk, so you fetch only the rest |
| Heavy decoding | `ImageLoader` decodes in the background and shrinks the photo to the size of the view |
| Slow scrolling | a memory cache shows a photo it has seen at once; `prefetch` prepares photos before they appear |
| Avatars | `AvatarView` shows the photo in a circle or the person's initials, with an optional edit menu |
| Huge uploads | `ImagePickerViewModel` compresses a picked photo to JPEG or HEIC at the size you set, and saves it in one call |

## What's inside

| Type | Use it to |
| --- | --- |
| `CloudKitAssetCache` | keep asset files on disk between launches, and skip downloading the ones you have |
| `CachedImage` | show a photo, with a placeholder while it loads |
| `AvatarView` | show a round avatar, or initials when there is no photo; let people pick or remove it |
| `ImagePickerViewModel` | let people pick, replace or remove a photo in an edit form, and get a compressed file to save |
| `ImageCompressionPreset` | say how small a saved photo must be: longest side in pixels, size in KB, JPEG or HEIC |
| `ImageLoader` | the engine behind the views: prefetch, cache control, loading outside a view |
| `PlatformImage` | `UIImage` on iOS, `NSImage` on macOS |

## How it works

CloudKitImages keeps photos in two layers:

1. **Disk** — `CloudKitAssetCache`. When you read a record, it copies the asset into the Caches folder under a name made from the record ID and its change tag. The same photo keeps the same URL across launches; when the record changes, the new photo gets a new file and the old one is deleted.
2. **Memory** — `ImageLoader`. `CachedImage` and `AvatarView` ask it for a URL and the size they show it at. It decodes the file on a background thread, shrinks it to that size, and keeps the result in memory. If several views ask for the same photo at once, it's decoded once.

When people add a photo, `ImagePickerViewModel` compresses it to a JPEG or HEIC file. You save that file as a `CKAsset`, and the photo goes straight into the memory cache — lists show it at once.

## Installation

**Xcode:** File → Add Package Dependencies… → paste the URL below → add the `CloudKitImages` library to your app targets.

```
https://github.com/BenjiLoyaApple/CloudKitImages
```

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/BenjiLoyaApple/CloudKitImages", from: "0.8.0")
]
```

Then `import CloudKitImages` in the files that use it.

## 1. Keep asset files between launches

Use `CloudKitAssetCache.stableURL` instead of `CKAsset.fileURL` when you turn a record into your model:

```swift
let imageURL = CloudKitAssetCache.stableURL(for: record, assetKey: "image", subdirectory: "PostPhotos")
```

- `subdirectory` is a folder in Caches, one per kind of photo: `"PostPhotos"`, `"Avatars"`.
- It's safe to call while you map records, even on the main thread: the copy is an APFS clone, so it's instant and takes no extra space.
- Each folder keeps up to 200 MB. When it grows past that, the files used longest ago are deleted until it's down to 140 MB, so the cleanup doesn't run again after every new photo. The folder is checked once, a couple of seconds after new files arrive — not after every file.
- For other files, such as videos, pass `fileExtension: "mp4"`. The default is `"jpg"`.

**Skip downloading photos you already have.** Fetch lists without the asset field (`desiredKeys`), then fetch the asset only for records whose file isn't on disk yet:

```swift
let missing = records
    .filter { CloudKitAssetCache.needsAsset(for: $0, subdirectory: "PostPhotos") }
    .map(\.recordID)
let results = try await database.records(for: missing, desiredKeys: ["image"])
for case .success(let record) in results.values {
    CloudKitAssetCache.store(record, assetKey: "image", subdirectory: "PostPhotos")
}
```

`store` also remembers records that have no photo at all, so they aren't fetched again during this launch.

## 2. Show a photo

The short form gives you a resizable image and a light gray placeholder:

```swift
CachedImage(url: post.imageURL)
    .scaledToFill()
    .frame(height: 220)
    .clipShape(.rect(cornerRadius: 16))
```

For your own look, pass two closures: the first gets the loaded `Image`, the second shows until it's ready, when there is no photo, or when it can't be loaded:

```swift
CachedImage(url: post.imageURL) { image in
    image
        .resizable()
        .scaledToFill()
} placeholder: {
    Image(systemName: "photo")
        .foregroundStyle(.tertiary)
}
```

**Each phase, like `AsyncImage`.** To show something different while loading and on failure, take the phase. It's SwiftUI's own `AsyncImagePhase`, so code written for `AsyncImage` works as it is:

```swift
CachedImage(url: post.imageURL) { phase in
    switch phase {
    case .success(let image):
        image
            .resizable()
            .scaledToFill()
    case .failure:
        Image(systemName: "exclamationmark.triangle")
    default:
        ProgressView()
    }
}
```

**Size.** `CachedImage` measures itself and decodes the photo at exactly the pixels it needs to cover the view — sharp, but never bigger than needed. A 4000×3000 photo in a 100 pt thumbnail takes about 0.4 MB of memory instead of 48 MB. If the view grows (for example, in an animation), the previous photo stays on screen until the sharper one is ready. And when a cell scrolls back into view, any size of that photo already in memory shows right away, so there's no placeholder flash.

To decode at a fixed size instead, pass `maxPixel`, the longest side in pixels:

```swift
CachedImage(url: post.imageURL, maxPixel: 900)
```

**Fade-in.** A photo read from disk fades in over 0.2 seconds. One that's already in memory appears at once, without a placeholder. Pass your own animation, or `nil` to turn it off — for example, in a dense grid:

```swift
CachedImage(url: post.imageURL, animation: nil)
```

## 3. Prefetch

Prepare photos before they appear — for example, the next page of a list, or the posts on the first screen while the splash is showing. Pass the largest size they show at, in pixels:

```swift
ImageLoader.prefetch(posts.compactMap(\.imageURL), maxPixel: 1200)
```

Every view that shows them at that size or smaller — a full-width card, a thumbnail, an avatar — finds them in memory and shows them at once. A view that needs them larger decodes a sharper copy.

## 4. Show an avatar

```swift
AvatarView(url: user.avatarURL, fullName: user.fullName, size: 44)
```

- With a photo, it shows the photo in a circle, decoded at exactly the size on screen.
- Without one, it shows up to two initials on a gray circle: "Benji Loya" → **BL**, "Maria" → **M**.

Style the initials with the standard modifiers:

```swift
AvatarView(fullName: user.fullName, size: 44)
    .foregroundStyle(.white)
    .backgroundStyle(.indigo.gradient)
```

**Editable avatar.** Give it the photo's `ImagePickerViewModel` (see the next section) and it gets a button: **+** opens the photo picker; when there is a photo, a menu offers **Choose Another Photo** and **Remove Photo**:

```swift
AvatarView(photo: avatar, fullName: draft.fullName, size: 120)
```

To handle the choice yourself, pass `onPick` and `onRemove` instead; leave one out to hide that option.

## 5. Let people pick, change or remove a photo

Create one `ImagePickerViewModel` per photo in your form. Give it a compression preset and the current photo, if there is one:

```swift
extension ImageCompressionPreset {
    static let avatar = ImageCompressionPreset(maxPixel: 300, targetKB: 50)
    static let cover = ImageCompressionPreset(maxPixel: 1200, targetKB: 100, format: .heic)
}

@State private var photo = ImagePickerViewModel(preset: .cover, originalURL: post.imageURL)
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

    if photo.isRemoved {
        Button("Keep Current Photo") { photo.discardChanges() }
    } else if photo.originalURL != nil || photo.pickedImage != nil {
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
    guard let image = PlatformImage(data: try Data(contentsOf: url)) else { throw ImageError.loadFailed }
    return image
}
```

What `pick` does:

- Loads and compresses in the background: shrinks the photo until its longest side fits `maxPixel`, then lowers quality until the file fits `targetKB`. Small photos are never enlarged.
- Saves JPEG by default. `format: .heic` gives the same quality in about half the size; every Apple device reads it, but some web browsers and other platforms don't — keep JPEG if the photo also goes to a website or Android.
- Fills transparent areas with white — a PNG logo keeps a white background, not a black one.
- If the person picks again before the first photo is ready, only the newer one is kept.
- On failure, `error` gets a message ready to show.

| Property | What it tells |
| --- | --- |
| `displayImage` | the photo to show: the picked or just saved one, or `nil` |
| `pickedImage` | a new photo that isn't saved yet |
| `originalURL` | the saved photo |
| `isRemoved` | the person removed the photo |
| `hasChanges` | something changed, so there is something to save |
| `pickGeneration` | changes on every pick, remove and save — use it to tie your own data (such as a video) to the current pick |

`remove()` marks the photo as removed; `discardChanges()` drops a picked photo or a removal and goes back to the saved one.

## 6. Save

One call does it all:

```swift
func save() async throws {
    try await photo.save { fileURL in
        record["image"] = fileURL.map { CKAsset(fileURL: $0) }
        let saved = try await database.save(record)
        return CloudKitAssetCache.stableURL(for: saved, assetKey: "image", subdirectory: "PostPhotos")
    }
}
```

`save` gives your closure the file to store and expects the saved photo's URL back. Around it, it:

- waits if the photo is still being compressed;
- passes a new temporary file if a photo was picked, `nil` if it was removed, or the original URL if nothing changed;
- deletes the temporary file afterwards, even if your closure throws;
- puts the new photo into the memory cache under the returned URL, so lists show it at once without reading it again;
- resets the form: `originalURL` becomes the saved URL, and `hasChanges` becomes `false`.

When the photo is saved together with other fields, build the whole record inside the closure:

```swift
try await photo.save { imageURL in
    let saved = try await store.save(Post(title: title, imageURL: imageURL))
    return saved.imageURL
}
```

## Cache control

```swift
ImageLoader.memoryLimit = 150_000_000                          // memory cache size in bytes; by default an eighth of the device's memory, at most 512 MB
ImageLoader.prime(image, for: url)                              // put an image you already have into the cache
ImageLoader.invalidate(url)                                     // drop one photo in every size, for example after deleting the record
ImageLoader.removeAll()                                         // empty the memory cache
CloudKitAssetCache.removeAll(in: "Avatars")                     // delete a folder of files, for example on sign-out
let image = await ImageLoader.image(for: url, maxPixel: 300)    // load outside a view
```

These settings belong to the whole app, the way `URLCache.shared` does: one memory cache and one set of folders, shared by every view.

The system also empties the memory cache when the device runs low on memory, and may clear the Caches folder when it runs low on space. Photos are then read or downloaded again.

## Photos at web addresses

CloudKitImages is built for CloudKit, where every photo is a local file. If some photos in your app come from web addresses, plug in a downloader once at launch — `URLSession`, or a web image library such as Kingfisher. `CachedImage` and `AvatarView` then show both kinds:

```swift
ImageLoader.remoteLoader = { url, maxPixel in
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return PlatformImage(data: data)
}
```

Without a remote loader, web URLs show the placeholder.

## Localization

CloudKitImages's texts — the avatar menu and error messages — are translated into English, Russian and Arabic inside the package. They follow the language of your app, with nothing to set up.

## Changes

See [CHANGELOG.md](CHANGELOG.md) and [Releases](https://github.com/BenjiLoyaApple/CloudKitImages/releases).

## License

MIT. See [LICENSE](LICENSE).
