import SwiftUI

#if canImport(UIKit)
import UIKit

/// `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = UIImage

extension Image {
    /// Creates an image from a `UIImage` or `NSImage`.
    public init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}
#else
import AppKit

/// `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = NSImage

extension Image {
    /// Creates an image from a `UIImage` or `NSImage`.
    public init(platformImage: PlatformImage) {
        self.init(nsImage: platformImage)
    }
}

nonisolated extension NSImage {
    /// Creates an image at the size of the bitmap.
    public convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: .zero)
    }

    var cgImage: CGImage? {
        cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
#endif
