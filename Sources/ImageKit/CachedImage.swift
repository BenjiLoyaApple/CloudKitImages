import SwiftUI

// MARK: - CachedImage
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
    public init(url: URL?, maxPixel: CGFloat? = nil, animation: Animation? = .easeOut(duration: 0.2)) {
        self.init(url: url, maxPixel: maxPixel, animation: animation) { image in
            image.resizable()
        } placeholder: {
            Color.secondary.opacity(0.12)
        }
    }
}
