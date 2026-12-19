// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Like SwiftMathGallery, the example owns its app-level dependencies.
// The root Typography package never imports a gallery or diagram engine.
var products: [Product] = [.library(name: "SwiftTypographyGallery", targets: ["SwiftTypographyGallery"])]
var targets: [Target] = [
    .target(name: "SwiftTypographyGallery"),
    .testTarget(name: "SwiftTypographyGalleryTests", dependencies: ["SwiftTypographyGallery"])
]
#if os(macOS)
products.append(.executable(name: "swift-typography-gallery", targets: ["SwiftTypographyGalleryMac"]))
targets.append(.executableTarget(name: "SwiftTypographyGalleryMac", dependencies: ["SwiftTypographyGallery"]))
#endif

let package = Package(
    name: "SwiftTypographyGallery",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v6]
)
