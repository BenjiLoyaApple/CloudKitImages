import SwiftUI

#if canImport(UIKit)
import UIKit

public typealias PlatformImage = UIImage

extension Image {
    public init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}
#else
import AppKit

public typealias PlatformImage = NSImage

extension Image {
    public init(platformImage: PlatformImage) {
        self.init(nsImage: platformImage)
    }
}

nonisolated extension NSImage {
    public convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: .zero)
    }

    public var cgImage: CGImage? {
        cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    public func jpegData(compressionQuality: CGFloat) -> Data? {
        guard let cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cgImage)
            .representation(using: .jpeg, properties: [.compressionFactor: compressionQuality])
    }
}
#endif
