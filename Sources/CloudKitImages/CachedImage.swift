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
public struct CachedImage<Content: View>: View {
    private let url: URL?
    private let maxPixel: CGFloat?
    private let animation: Animation?
    private let content: (AsyncImagePhase) -> Content

    @Environment(\.displayScale) private var displayScale
    @State private var viewSize: CGSize = .zero
    @State private var loaded: Loaded?

    /// Creates a view that shows each phase of the load, the way `AsyncImage` does.
    ///
    /// ```swift
    /// CachedImage(url: post.imageURL) { phase in
    ///     switch phase {
    ///     case .success(let image):
    ///         image.resizable().scaledToFill()
    ///     case .failure:
    ///         Image(systemName: "photo")
    ///     default:
    ///         ProgressView()
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - url: The photo to show. `nil` gives the empty phase.
    ///   - maxPixel: The longest side to decode the photo at, in pixels.
    ///     `nil` decodes it at the size of the view on screen.
    ///   - animation: How the photo appears the first time it loads. `nil` shows it without animation.
    ///   - content: The view for the current phase. The failure phase carries ``ImageError/loadFailed``.
    public init(
        url: URL?,
        maxPixel: CGFloat? = nil,
        animation: Animation? = .easeOut(duration: 0.2),
        @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.maxPixel = maxPixel
        self.animation = animation
        self.content = content
    }

    public var body: some View {
        let request = request
        let cached = request.flatMap { ImageLoader.cachedImage(for: $0.url, size: $0.size) }
        let phase = phase(cached: cached)
        ZStack {
            content(phase)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewSize = $0 }
        .task(id: request) {
            guard let request, cached == nil else { return }
            let image = await ImageLoader.image(for: request.url, size: request.size)
            guard !Task.isCancelled else { return }
            withAnimation(phase.image == nil ? animation : nil) {
                loaded = Loaded(url: request.url, image: image)
            }
        }
    }

    private func phase(cached: PlatformImage?) -> AsyncImagePhase {
        guard let url else { return .empty }
        let current = loaded?.url == url ? loaded : nil
        if let image = cached ?? current?.image ?? ImageLoader.anyCachedImage(for: url) {
            return .success(Image(platformImage: image))
        }
        return current == nil ? .empty : .failure(ImageError.loadFailed)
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

    private struct Loaded {
        let url: URL
        let image: PlatformImage?
    }
}

extension CachedImage {
    /// Creates a view with your own content and placeholder.
    ///
    /// - Parameters:
    ///   - url: The photo to show. `nil` shows the placeholder.
    ///   - maxPixel: The longest side to decode the photo at, in pixels.
    ///     `nil` decodes it at the size of the view on screen.
    ///   - animation: How the photo appears the first time it loads. `nil` shows it without animation.
    ///   - content: The view to show for the loaded image.
    ///   - placeholder: The view to show while the photo loads, when there is none, and when it can't be loaded.
    public init<I: View, P: View>(
        url: URL?,
        maxPixel: CGFloat? = nil,
        animation: Animation? = .easeOut(duration: 0.2),
        @ViewBuilder content: @escaping (Image) -> I,
        @ViewBuilder placeholder: @escaping () -> P
    ) where Content == _ConditionalContent<I, P> {
        self.init(url: url, maxPixel: maxPixel, animation: animation) { phase in
            if let image = phase.image {
                content(image)
            } else {
                placeholder()
            }
        }
    }
}

extension CachedImage where Content == _ConditionalContent<Image, Color> {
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
