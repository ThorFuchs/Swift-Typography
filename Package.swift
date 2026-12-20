// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-Typography is the typography engine of the Swift diagram family:
// reading OpenType tables, shaping, measuring and rendering text. It loads
// the vendored font files from Swift-Fonts and holds no fonts itself.
//
//   Swift-Fonts → Swift-Typography → Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
// Native Linux shims are isolated from the portable core and Apple builds.
var typographyDependencies: [Target.Dependency] = [
    "TypographyOpenTypeCore", "TypographyDigest", .product(name: "Fonts", package: "Swift-Fonts")
]
var backendTargets: [Target] = []
#if os(Linux)
// SwiftPM targets and Clang modules must coexist with other packages wrapping the same libraries.
typographyDependencies += ["CTypographyHarfBuzz", "CTypographyFreeType"]
backendTargets += [
    .systemLibrary(name: "CTypographyHarfBuzz", pkgConfig: "harfbuzz", providers: [.apt(["libharfbuzz-dev"])]),
    .systemLibrary(name: "CTypographyFreeType", pkgConfig: "freetype2", providers: [.apt(["libfreetype-dev"])])
]
#endif

let package = Package(
    name: "Swift-Typography",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "Typography", targets: ["Typography"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "8ea76fee2a35e813ea393f502d5bd26d7b844f6b"), // Swift-Fonts#29 candidate: per-category runtime packs (projection 181423c7…); draft only
        // Same major as Swift Math Engine 1.0.1; a range so consumers on later 5.x minors still resolve.
        // Swift Crypto only links on Linux.
        .package(url: "https://github.com/apple/swift-crypto.git", "5.2.0"..<"6.0.0"),
    ],
    targets: [
        // Package-internal staged extraction; no public product until cross-repo qualification.
        .target(name: "TypographyOpenTypeCore"),
        .target(name: "TypographyDigest", dependencies: [.product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))]),
        .target(name: "Typography", dependencies: typographyDependencies),
        .testTarget(name: "TypographyOpenTypeCoreTests", dependencies: ["TypographyOpenTypeCore"]),
        .testTarget(name: "TypographyTests", dependencies: ["Typography", "TypographyDigest", .product(name: "Fonts", package: "Swift-Fonts"),
                                                            .product(name: "AllFontPacks", package: "Swift-Fonts")]),
    ] + backendTargets,
    swiftLanguageModes: [.v6]
)
