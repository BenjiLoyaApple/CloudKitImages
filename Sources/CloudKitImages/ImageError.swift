import Foundation

// MARK: - ImageError
/// An error from CloudKitImages, with a message to show people.
public enum ImageError: LocalizedError, Sendable {
    /// The photo couldn't be loaded or decoded.
    case loadFailed
    /// The photo couldn't be compressed to fit the preset.
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .loadFailed:
            String(localized: "The image couldn't be loaded.", bundle: .module)
        case .encodingFailed:
            String(localized: "Failed to encode image.", bundle: .module)
        }
    }
}
