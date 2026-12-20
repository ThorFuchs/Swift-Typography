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
        // Wave 2 shared candidate graph (Swift-Typography#22, Integration/Wave2Client): one revision per package.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", revision: "9e182a50348f233681c84e623150de8c5fbaa98d"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "d163a6e1fe806a431aaa76297139e87ee5729997"),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", .upToNextMinor(from: "0.3.1")),
        // Not imported here; pins DiagramKit's DesignTokens to the CT-D01 candidate so the gallery
        // resolves the same DesignTokens as the shared graph instead of release 0.2.1.
        .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", revision: "4954e2b57a21360fd45c06bb8536d7062b1539aa"),
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
