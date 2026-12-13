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
    @State private var asyncImage: PlatformImage?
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
    private var displayImage: PlatformImage? { image ?? asyncImage }

    // MARK: - Layout constants
    private var editIconSize: CGFloat { max(16, size * 0.25) }
    private var editCenterOffset: CGFloat { (size / 2) * 0.72 }

    // MARK: - Body
    public var body: some View {
        ZStack {
            content
                .frame(width: size, height: size)
                .clipShape(Circle())

            if isEditable {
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
            let loaded = await ImageLoader.image(for: sourceURL)
            guard !Task.isCancelled else { return }
            asyncImage = loaded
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

    private var editButton: some View {
        Button {
            if displayImage != nil {
                onRemove?()
            } else {
                showPicker = true
            }
        } label: {
            Image(systemName: displayImage == nil ? "plus.circle.fill" : "xmark.circle.fill")
                .font(.system(size: editIconSize))
                .foregroundStyle(.black)
                .background(Circle().fill(.white))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Initials
private struct InitialsView: View {
    let name: String
    var size: CGFloat = 100

    private var initials: String {
        let parts = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
        let first = parts.first?.first.map { String($0).uppercased() } ?? ""
        let second = parts.dropFirst().first?.first.map { String($0).uppercased() } ?? ""
        return first + second
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.gray.opacity(0.15))
         
            if !initials.isEmpty {
                Text(initials)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .default))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: size, height: size)
    }
}


#Preview("AvatarView – samples") {
    VStack(spacing: 34) {
        AvatarView(url: URL(string: "https://picsum.photos/200"), fullName: "Benji Loya", size: 120)
        AvatarView(fullName: "Alex Johnson", size: 120, isEditable: true, onPick: { _ in }, onRemove: { })
        AvatarView(fullName: "", size: 120)
    }
    .padding()
}
