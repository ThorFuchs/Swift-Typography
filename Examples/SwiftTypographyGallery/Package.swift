// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Like SwiftMathGallery, the example owns its app-level dependencies.
// The root Typography package never imports a gallery or diagram engine.
//
// Rendering goes through Swift-Typography-Graphics' TypographyDiagrams adapter with its native
// provider. The gallery takes Swift-Typography 0.2.x (the adapter's own range) and links every
// Swift-Fonts runtime pack through `AllFontPacks`, so all runtime families can be drawn.
var products: [Product] = [.library(name: "SwiftTypographyGallery", targets: ["SwiftTypographyGallery"])]
var targets: [Target] = [
    .target(name: "SwiftTypographyGallery", dependencies: [
        .product(name: "TypographyDiagrams", package: "Swift-Typography-Graphics"),
        .product(name: "TypographyGraphics", package: "Swift-Typography-Graphics"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        .product(name: "Fonts", package: "Swift-Fonts"),
        .product(name: "AllFontPacks", package: "Swift-Fonts"),
    ]),
    .testTarget(name: "SwiftTypographyGalleryTests", dependencies: ["SwiftTypographyGallery"],
                resources: [.copy("SharedRequests")])
]
#if os(macOS)
products.append(.executable(name: "swift-typography-gallery", targets: ["SwiftTypographyGalleryMac"]))
targets.append(.executableTarget(name: "SwiftTypographyGalleryMac", dependencies: ["SwiftTypographyGallery"]))
#endif

let package = Package(
    name: "SwiftTypographyGallery",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: products,
    dependencies: [
        // Swift-Typography-Graphics main (Typography 0.2.x range); no release carries it yet.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", revision: "3c558ca789e540d50292819ba9eead0621ab9b94"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", .upToNextMinor(from: "0.2.0")),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", .upToNextMinor(from: "0.3.1")),
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
