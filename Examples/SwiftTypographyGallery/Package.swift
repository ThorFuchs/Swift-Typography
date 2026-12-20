// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Like SwiftMathGallery, the example owns its app-level dependencies.
// The root Typography package never imports a gallery or diagram engine.
//
// Rendering goes through Swift-Typography-Graphics' TypographyDiagrams adapter with its native
// provider, which brings Swift-Typography by URL. The gallery therefore takes Swift-Typography
// through the adapter (same identity, one revision) instead of a path dependency on `../..`.
// Wave 1 candidate pins: Swift-Typography-Graphics PR 9 → Swift-Typography PR 21. Re-pin both
// together; move to released versions after the release train.
var products: [Product] = [.library(name: "SwiftTypographyGallery", targets: ["SwiftTypographyGallery"])]
var targets: [Target] = [
    .target(name: "SwiftTypographyGallery", dependencies: [
        .product(name: "TypographyDiagrams", package: "Swift-Typography-Graphics"),
        .product(name: "TypographyGraphics", package: "Swift-Typography-Graphics"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "DiagramKit", package: "Swift-DiagramKit"),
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
        .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", revision: "159959fc514b870ffee1eab517b9e9625774c033"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "c12443159e6b4c0c9ab9245833a8816daa023a82"),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", .upToNextMinor(from: "0.3.1")),
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
