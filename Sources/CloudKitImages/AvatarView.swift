import SwiftUI
import PhotosUI

public struct AvatarView: View {

    // MARK: - Configuration
    private let sourceURL: URL?
    private let image: PlatformImage?
    private let fullName: String

    private let size: CGFloat

    private let isEditable: Bool
    private let onPick: ((PhotosPickerItem) -> Void)?
    private let onRemove: (() -> Void)?

    // MARK: - Async state
    @Environment(\.displayScale) private var displayScale
    @State private var loadedImage: PlatformImage?
    @State private var loadedURL: URL?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false

    public init(
        url: URL? = nil,
        image: PlatformImage? = nil,
        fullName: String,
        size: CGFloat = 100,
        isEditable: Bool = false,
        onPick: ((PhotosPickerItem) -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.sourceURL = url
        self.image = image
        self.fullName = fullName
        self.size = size
        self.isEditable = isEditable
        self.onPick = onPick
        self.onRemove = onRemove
    }

    // MARK: - Computed
    private var maxPixel: CGFloat { size * displayScale }

    private var displayImage: PlatformImage? {
        image
            ?? sourceURL.flatMap { ImageLoader.cachedImage(for: $0, maxPixel: maxPixel) }
            ?? (loadedURL == sourceURL ? loadedImage : nil)
    }

    private var canPick: Bool { isEditable && onPick != nil }
    private var canRemove: Bool { isEditable && onRemove != nil }

    // MARK: - Layout constants
    private var editIconSize: CGFloat { max(16, size * 0.25) }
    private var editCenterOffset: CGFloat { (size / 2) * 0.72 }

    // MARK: - Body
    public var body: some View {
        ZStack {
            content
                .frame(width: size, height: size)
                .clipShape(Circle())

            if canPick || (canRemove && displayImage != nil) {
                editButton
                    .offset(x: editCenterOffset, y: editCenterOffset)
            }
        }
        .frame(width: size, height: size)
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            onPick?(newItem)
            pickerItem = nil
        }
        .task(id: sourceURL) {
            guard let sourceURL, ImageLoader.cachedImage(for: sourceURL, maxPixel: maxPixel) == nil else { return }
            let loaded = await ImageLoader.image(for: sourceURL, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            loadedURL = sourceURL
            loadedImage = loaded
        }
    }

    @ViewBuilder
    private var content: some View {
        if let displayImage {
            Image(platformImage: displayImage)
                .resizable()
                .scaledToFill()
        } else {
            InitialsView(name: fullName, size: size)
        }
    }

    @ViewBuilder
    private var editButton: some View {
        if displayImage == nil {
            Button {
                showPicker = true
            } label: {
                editIcon("plus.circle.fill")
            }
            .buttonStyle(.plain)
        } else {
            Menu {
                if canPick {
                    Button(String(localized: "Choose Another Photo", bundle: .module), systemImage: "photo.on.rectangle") {
                        showPicker = true
                    }
                }
                if canRemove, let onRemove {
                    Button(String(localized: "Remove Photo", bundle: .module), systemImage: "trash", role: .destructive) {
                        onRemove()
                    }
                }
            } label: {
                editIcon("pencil.circle.fill")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        }
    }

    private func editIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: editIconSize))
            .foregroundStyle(.black)
            .background(Circle().fill(.white))
    }
}

// MARK: - Initials
struct InitialsView: View {
    let name: String
    var size: CGFloat = 100

    @Environment(\.backgroundStyle) private var backgroundStyle

    private var initials: String { Self.initials(from: name) }

    nonisolated static func initials(from name: String) -> String {
        name
            .split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(backgroundStyle ?? AnyShapeStyle(Color.gray.opacity(0.15)))
         
            if !initials.isEmpty {
                Text(initials)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .default))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: size, height: size)
    }
}


#Preview("AvatarView – samples") {
    VStack(spacing: 34) {
        AvatarView(fullName: "Alex Johnson", size: 120, isEditable: true, onPick: { _ in }, onRemove: { })
        AvatarView(fullName: "", size: 120)
    }
    .padding()
}
