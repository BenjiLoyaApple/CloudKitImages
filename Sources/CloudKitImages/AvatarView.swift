import SwiftUI
import PhotosUI

/// A round avatar: the person's photo, or their initials when there is none.
///
/// Pass `onPick` or `onRemove` to make it editable: a button on the edge opens the photo picker,
/// or a menu to choose another photo or remove it.
/// Set the color behind the initials with `backgroundStyle(_:)`.
///
/// ```swift
/// AvatarView(url: user.avatarURL, fullName: user.name, size: 80)
/// ```
public struct AvatarView: View {
    private let url: URL?
    private let image: PlatformImage?
    private let fullName: String
    private let size: CGFloat
    private let onPick: ((PhotosPickerItem) -> Void)?
    private let onRemove: (() -> Void)?

    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false

    /// Creates an avatar.
    ///
    /// - Parameters:
    ///   - url: The saved photo.
    ///   - image: A photo to show instead of `url`, such as one picked but not saved yet.
    ///   - fullName: The name to take initials from when there is no photo.
    ///   - size: The diameter, in points.
    ///   - onPick: Called with the photo chosen in the picker. Without it, there is no option to pick.
    ///   - onRemove: Called when the person chooses to remove the photo. Without it, there is no option to remove.
    public init(
        url: URL? = nil,
        image: PlatformImage? = nil,
        fullName: String,
        size: CGFloat = 100,
        onPick: ((PhotosPickerItem) -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.url = url
        self.image = image
        self.fullName = fullName
        self.size = size
        self.onPick = onPick
        self.onRemove = onRemove
    }

    /// Creates an editable avatar for the photo in an edit form.
    ///
    /// It shows the picked or saved photo and lets the person pick another one or remove it.
    ///
    /// ```swift
    /// AvatarView(photo: avatar, fullName: draft.fullName, size: 120)
    /// ```
    ///
    /// - Parameters:
    ///   - photo: The photo's state in the form.
    ///   - fullName: The name to take initials from when there is no photo.
    ///   - size: The diameter, in points.
    public init(photo: ImagePickerViewModel, fullName: String, size: CGFloat = 100) {
        self.init(
            url: photo.isRemoved ? nil : photo.originalURL,
            image: photo.displayImage,
            fullName: fullName,
            size: size,
            onPick: { photo.pick($0) },
            onRemove: { photo.remove() }
        )
    }

    private var hasPhoto: Bool { image != nil || url != nil }

    public var body: some View {
        ZStack {
            photo
                .frame(width: size, height: size)
                .clipShape(.circle)

            if onPick != nil || (onRemove != nil && hasPhoto) {
                editButton
                    .offset(x: size * 0.36, y: size * 0.36)
            }
        }
        .frame(width: size, height: size)
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            onPick?(item)
            pickerItem = nil
        }
    }

    @ViewBuilder
    private var photo: some View {
        if let image {
            Image(platformImage: image)
                .resizable()
                .scaledToFill()
        } else {
            CachedImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                InitialsView(name: fullName, size: size)
            }
        }
    }

    @ViewBuilder
    private var editButton: some View {
        if hasPhoto {
            Menu {
                if onPick != nil {
                    Button(String(localized: "Choose Another Photo", bundle: .module), systemImage: "photo.on.rectangle") {
                        showPicker = true
                    }
                }
                if let onRemove {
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
        } else {
            Button {
                showPicker = true
            } label: {
                editIcon("plus.circle.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private func editIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: max(16, size * 0.25)))
            .foregroundStyle(.primary)
            .background(.background, in: .circle)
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
        AvatarView(fullName: "Alex Johnson", size: 120, onPick: { _ in }, onRemove: { })
        AvatarView(fullName: "", size: 120)
    }
    .padding()
}
