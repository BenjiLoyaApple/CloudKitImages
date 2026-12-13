// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CloudKitImages",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "CloudKitImages", targets: ["CloudKitImages"])],
    targets: [
        .target(name: "CloudKitImages", resources: [.process("Resources")]),
        .testTarget(name: "CloudKitImagesTests", dependencies: ["CloudKitImages"])
    ]
)
