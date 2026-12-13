// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ImageKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "ImageKit", targets: ["ImageKit"])],
    targets: [
        .target(name: "ImageKit", resources: [.process("Resources")]),
        .testTarget(name: "ImageKitTests", dependencies: ["ImageKit"])
    ]
)
