import SwiftUI

// MARK: - CachedImage
public struct CachedImage<Content: View, Placeholder: View>: View {

    private let url: URL?
    private let maxPixel: CGFloat?
    @ViewBuilder private let content: (Image) -> Content
    @ViewBuilder private let placeholder: () -> Placeholder

    @State private var loadedImage: PlatformImage?
    @State private var loadedKey: ReloadKey?

    public init(
        url: URL?,
        maxPixel: CGFloat? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.maxPixel = maxPixel
        self.content = content
        self.placeholder = placeholder
    }

    public var body: some View {
        let key = ReloadKey(url: url, maxPixel: maxPixel)
        let cached = url.flatMap { ImageLoader.cachedImage(for: $0, maxPixel: maxPixel) }
        Group {
            if let image = cached ?? (loadedKey == key ? loadedImage : nil) {
                content(Image(platformImage: image))
            } else {
                placeholder()
            }
        }
        .task(id: key) {
            let loaded = await ImageLoader.image(for: url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            loadedKey = key
            loadedImage = loaded
        }
    }

    private struct ReloadKey: Equatable {
        let url: URL?
        let maxPixel: CGFloat?
    }
}

extension CachedImage where Content == Image, Placeholder == Color {
    public init(url: URL?, maxPixel: CGFloat? = nil) {
        self.init(url: url, maxPixel: maxPixel) { image in
            image.resizable()
        } placeholder: {
            Color.secondary.opacity(0.12)
        }
    }
}
