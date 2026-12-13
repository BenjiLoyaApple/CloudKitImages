import SwiftUI

// MARK: - CachedImage
/// A view that shows a photo from a file or web URL, with a placeholder while it loads.
///
/// The photo is decoded on a background thread at the size the view takes on screen,
/// fades in, and stays in memory, so the next time it shows at once.
///
/// ```swift
/// CachedImage(url: post.imageURL)
///     .scaledToFill()
///     .frame(height: 220)
///     .clipped()
/// ```
///
/// Web URLs load through ``ImageLoader/remoteLoader``.
public struct CachedImage<Content: View, Placeholder: View>: View {

    private let url: URL?
    private let maxPixel: CGFloat?
    private let animation: Animation?
    @ViewBuilder private let content: (Image) -> Content
    @ViewBuilder private let placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @State private var viewSize: CGSize = .zero
    @State private var loadedImage: PlatformImage?
    @State private var loadedRequest: Request?

    /// Creates a view with your own content and placeholder.
    ///
    /// - Parameters:
    ///   - url: The photo to show. `nil` shows the placeholder.
    ///   - maxPixel: The longest side to decode the photo at, in pixels.
    ///     `nil` decodes it at the size of the view on screen.
    ///   - animation: How the photo appears the first time it loads. `nil` shows it without animation.
    ///   - content: The view to show for the loaded image.
    ///   - placeholder: The view to show while the photo loads, and when there is none.
    public init(
        url: URL?,
        maxPixel: CGFloat? = nil,
        animation: Animation? = .easeOut(duration: 0.2),
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.maxPixel = maxPixel
        self.animation = animation
        self.content = content
        self.placeholder = placeholder
    }

    public var body: some View {
        let request = request
        let cached = request.flatMap { ImageLoader.cachedImage(for: $0.url, size: $0.size) }
        let shown = cached
            ?? (loadedImage != nil && loadedRequest?.url == url ? loadedImage : nil)
            ?? url.flatMap { ImageLoader.anyCachedImage(for: $0) }
        ZStack {
            if let image = shown {
                content(Image(platformImage: image))
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewSize = $0 }
        .task(id: request) {
            guard let request, cached == nil else { return }
            let loaded = await ImageLoader.image(for: request.url, size: request.size)
            guard !Task.isCancelled else { return }
            withAnimation(shown == nil ? animation : nil) {
                loadedRequest = request
                loadedImage = loaded
            }
        }
    }

    private var request: Request? {
        guard let url else { return nil }
        if let maxPixel { return Request(url: url, size: .maxPixel(maxPixel)) }
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let bucket: CGFloat = 100
        let pixels = CGSize(
            width: (viewSize.width * displayScale / bucket).rounded(.up) * bucket,
            height: (viewSize.height * displayScale / bucket).rounded(.up) * bucket
        )
        return Request(url: url, size: .filling(pixels))
    }

    private struct Request: Equatable {
        let url: URL
        let size: ImageLoader.Size
    }
}

extension CachedImage where Content == Image, Placeholder == Color {
    /// Creates a view that shows a resizable image, with a light gray placeholder.
    ///
    /// - Parameters:
    ///   - url: The photo to show. `nil` shows the placeholder.
    ///   - maxPixel: The longest side to decode the photo at, in pixels.
    ///     `nil` decodes it at the size of the view on screen.
    ///   - animation: How the photo appears the first time it loads. `nil` shows it without animation.
    public init(url: URL?, maxPixel: CGFloat? = nil, animation: Animation? = .easeOut(duration: 0.2)) {
        self.init(url: url, maxPixel: maxPixel, animation: animation) { image in
            image.resizable()
        } placeholder: {
            Color.secondary.opacity(0.12)
        }
    }
}
